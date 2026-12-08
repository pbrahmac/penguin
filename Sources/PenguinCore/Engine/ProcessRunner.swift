import Darwin
import Foundation

public struct ProcessSpec: Sendable, Equatable {
    public var executable: URL
    public var arguments: [String]
    public var environment: [String: String]
    public var workingDirectory: URL?

    public init(executable: URL, arguments: [String], environment: [String: String], workingDirectory: URL? = nil) {
        self.executable = executable
        self.arguments = arguments
        self.environment = environment
        self.workingDirectory = workingDirectory
    }
}

public enum ProcessEvent: Sendable, Equatable {
    case stdoutLine(String)
    case stderrLine(String)
}

public struct ProcessExit: Sendable, Equatable {
    public var code: Int32
    public var terminatingSignal: Int32?
    public var wasCancelled: Bool

    public init(code: Int32, terminatingSignal: Int32? = nil, wasCancelled: Bool = false) {
        self.code = code
        self.terminatingSignal = terminatingSignal
        self.wasCancelled = wasCancelled
    }

    public var succeeded: Bool { code == 0 && terminatingSignal == nil }
}

public enum ProcessError: Error, Sendable, Equatable {
    case spawnFailed(Int32)
    case timeout
    case alreadyRunning
}

/// Spawns a child in its own process group using `posix_spawn`, drains stdout
/// and stderr concurrently, and terminates the whole group with escalating
/// signals. Foundation.Process is not used because it cannot create the
/// process group that cancellation needs.
public actor ProcessRunner {
    private var pid: pid_t?
    private var exited = false
    private var cancelRequested = false
    private var timedOut = false
    private var escalationTask: Task<Void, Never>?

    private let maxLineBytes: Int

    public init(maxLineBytes: Int = 1_048_576) {
        self.maxLineBytes = maxLineBytes
    }

    public func run(
        _ spec: ProcessSpec,
        timeout: Duration? = nil,
        onStarted: (@Sendable (pid_t) -> Void)? = nil,
        onEvent: @escaping @Sendable (ProcessEvent) -> Void
    ) async throws -> ProcessExit {
        if pid != nil {
            throw ProcessError.alreadyRunning
        }

        let spawned = try Self.spawn(spec)
        pid = spawned.pid
        let processGroup = spawned.pid
        onStarted?(processGroup)
        if cancelRequested {
            kill(-processGroup, SIGINT)
            beginEscalation()
        }

        let lineLimit = maxLineBytes
        let stdoutReader = Task.detached(priority: .utility) {
            Self.readLines(fd: spawned.stdout, maxLineBytes: lineLimit) { line in
                onEvent(.stdoutLine(line))
            }
        }
        let stderrReader = Task.detached(priority: .utility) {
            Self.readLines(fd: spawned.stderr, maxLineBytes: lineLimit) { line in
                onEvent(.stderrLine(line))
            }
        }

        let timeoutTask: Task<Void, Never>? = timeout.map { duration in
            Task.detached { [weak self] in
                try? await Task.sleep(for: duration)
                await self?.escalateForTimeout()
            }
        }

        let exitStatus = await withCheckedContinuation { (continuation: CheckedContinuation<Int32, Never>) in
            DispatchQueue.global(qos: .utility).async {
                var status: Int32 = 0
                var result: pid_t
                repeat {
                    result = waitpid(processGroup, &status, 0)
                } while result == -1 && errno == EINTR
                continuation.resume(returning: status)
            }
        }

        await stdoutReader.value
        await stderrReader.value
        timeoutTask?.cancel()
        escalationTask?.cancel()

        let cancelled = cancelRequested
        let didTimeOut = timedOut
        exited = true
        pid = nil
        cancelRequested = false
        timedOut = false

        let signal = Self.terminatingSignal(from: exitStatus)
        let code = Self.exitCode(from: exitStatus)
        if didTimeOut {
            throw ProcessError.timeout
        }
        return ProcessExit(code: code, terminatingSignal: signal, wasCancelled: cancelled)
    }

    /// Requests cancellation. Sends SIGINT first (yt-dlp handles it cleanly),
    /// then escalates to SIGTERM and SIGKILL if the group does not exit.
    public func cancel() {
        guard !exited else { return }
        cancelRequested = true
        guard pid != nil else {
            // The child has not been spawned yet. `run` sends SIGINT and starts
            // escalation as soon as it has a process group.
            return
        }
        signalGroup(SIGINT)
        beginEscalation()
    }

    /// SIGINT first (yt-dlp handles it cleanly), then SIGTERM and SIGKILL if
    /// the group does not exit.
    private func beginEscalation() {
        guard escalationTask == nil else { return }
        escalationTask = Task.detached { [weak self] in
            guard let self else { return }
            if await self.waitForExit(seconds: 2.0) { return }
            await self.signalGroup(SIGTERM)
            if await self.waitForExit(seconds: 2.0) { return }
            await self.signalGroup(SIGKILL)
            _ = await self.waitForExit(seconds: 2.0)
        }
    }

    public func isRunning() -> Bool {
        pid != nil && !exited
    }

    private func escalateForTimeout() {
        guard !exited, let pid else { return }
        timedOut = true
        cancelRequested = true
        kill(-pid, SIGINT)
        escalationTask = Task.detached { [weak self] in
            guard let self else { return }
            if await self.waitForExit(seconds: 1.0) { return }
            await self.signalGroup(SIGTERM)
            if await self.waitForExit(seconds: 1.0) { return }
            await self.signalGroup(SIGKILL)
        }
    }

    private func signalGroup(_ signal: Int32) {
        guard let pid, !exited else { return }
        kill(-pid, signal)
    }

    private func waitForExit(seconds: Double) async -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if exited { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return exited
    }

    // MARK: - Spawn

    private struct Spawned {
        var pid: pid_t
        var stdout: Int32
        var stderr: Int32
    }

    private static func spawn(_ spec: ProcessSpec) throws -> Spawned {
        guard FileManager.default.isExecutableFile(atPath: spec.executable.path) else {
            throw ProcessError.spawnFailed(ENOENT)
        }
        var stdoutPipe: [Int32] = [0, 0]
        var stderrPipe: [Int32] = [0, 0]
        guard pipe(&stdoutPipe) == 0 else { throw ProcessError.spawnFailed(errno) }
        guard pipe(&stderrPipe) == 0 else {
            close(stdoutPipe[0]); close(stdoutPipe[1])
            throw ProcessError.spawnFailed(errno)
        }

        var fileActions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&fileActions)
        defer { posix_spawn_file_actions_destroy(&fileActions) }

        posix_spawn_file_actions_adddup2(&fileActions, stdoutPipe[1], STDOUT_FILENO)
        posix_spawn_file_actions_adddup2(&fileActions, stderrPipe[1], STDERR_FILENO)
        posix_spawn_file_actions_addclose(&fileActions, stdoutPipe[0])
        posix_spawn_file_actions_addclose(&fileActions, stderrPipe[0])
        posix_spawn_file_actions_addclose(&fileActions, stdoutPipe[1])
        posix_spawn_file_actions_addclose(&fileActions, stderrPipe[1])
        if let workingDirectory = spec.workingDirectory {
            posix_spawn_file_actions_addchdir(&fileActions, workingDirectory.path)
        }

        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        var flags = Int16(POSIX_SPAWN_SETPGROUP)
        #if os(macOS)
        flags |= Int16(POSIX_SPAWN_CLOEXEC_DEFAULT)
        #endif
        posix_spawnattr_setflags(&attributes, flags)
        posix_spawnattr_setpgroup(&attributes, 0)

        let argumentStrings = [spec.executable.path] + spec.arguments
        let environmentStrings = spec.environment.map { "\($0.key)=\($0.value)" }.sorted()
        var argumentPointers: [UnsafeMutablePointer<CChar>?] = argumentStrings.map { strdup($0) }
        var environmentPointers: [UnsafeMutablePointer<CChar>?] = environmentStrings.map { strdup($0) }
        argumentPointers.append(nil)
        environmentPointers.append(nil)
        defer {
            for pointer in argumentPointers where pointer != nil { free(pointer) }
            for pointer in environmentPointers where pointer != nil { free(pointer) }
        }

        var childPID: pid_t = 0
        let result = argumentPointers.withUnsafeMutableBufferPointer { argumentBuffer in
            environmentPointers.withUnsafeMutableBufferPointer { environmentBuffer in
                posix_spawn(
                    &childPID,
                    spec.executable.path,
                    &fileActions,
                    &attributes,
                    argumentBuffer.baseAddress,
                    environmentBuffer.baseAddress
                )
            }
        }

        // The child has its own copies after a successful spawn.
        close(stdoutPipe[1])
        close(stderrPipe[1])
        if result != 0 {
            close(stdoutPipe[0])
            close(stderrPipe[0])
            throw ProcessError.spawnFailed(result)
        }
        return Spawned(pid: childPID, stdout: stdoutPipe[0], stderr: stderrPipe[0])
    }

    // MARK: - Pipe draining

    private static func readLines(
        fd: Int32,
        maxLineBytes: Int,
        emit: @escaping @Sendable (String) -> Void
    ) {
        defer { close(fd) }
        var buffer = Data()
        var discarding = false
        var chunk = [UInt8](repeating: 0, count: 16_384)
        while true {
            let count = read(fd, &chunk, chunk.count)
            if count < 0 {
                if errno == EINTR { continue }
                break
            }
            if count == 0 { break }
            buffer.append(contentsOf: chunk[0..<count])
            // ffmpeg writes its status updates separated by carriage returns,
            // so treat both CR and LF as line terminators.
            while let terminator = buffer.firstIndex(where: { $0 == 0x0A || $0 == 0x0D }) {
                let lineData = buffer[buffer.startIndex..<terminator]
                buffer.removeSubrange(buffer.startIndex...terminator)
                if discarding {
                    discarding = false
                    continue
                }
                if lineData.count > maxLineBytes {
                    emit(String(decoding: lineData.prefix(maxLineBytes), as: UTF8.self))
                } else {
                    emit(decodeLine(lineData))
                }
            }
            if buffer.count > maxLineBytes {
                if !discarding {
                    emit(String(decoding: buffer.prefix(maxLineBytes), as: UTF8.self))
                    discarding = true
                }
                buffer.removeAll(keepingCapacity: true)
            }
        }
        if !buffer.isEmpty, !discarding {
            emit(decodeLine(buffer))
        }
    }

    private static func decodeLine(_ data: Data) -> String {
        var line = String(decoding: data, as: UTF8.self)
        if line.hasSuffix("\r") { line.removeLast() }
        return line
    }

    private static func exitCode(from status: Int32) -> Int32 {
        (status & 0x7F) == 0 ? (status >> 8) & 0xFF : -1
    }

    private static func terminatingSignal(from status: Int32) -> Int32? {
        let signal = status & 0x7F
        return signal == 0 ? nil : signal
    }
}
