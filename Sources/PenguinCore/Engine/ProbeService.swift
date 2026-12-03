import Foundation

public enum ProbeFailure: Error, Sendable, Equatable {
    case downloadError(DownloadError)
    case timeout
    case cancelled
}

/// Runs a bounded, cancellable metadata probe. Probes never share results with
/// a later download: signed media URLs in probe output expire.
public actor ProbeService {
    private let paths: PenguinPaths
    private var activeRunner: ProcessRunner?

    public init(paths: PenguinPaths) {
        self.paths = paths
    }

    public func cancel() {
        let runner = activeRunner
        Task { await runner?.cancel() }
    }

    public func probe(
        url: String,
        settings: Settings,
        tools: ResolvedTools,
        proxy: String?,
        playlist: Bool = false,
        collectionLimit: Int = 50,
        timeout: Duration = .seconds(45)
    ) async throws -> ProbeResult {
        let runner = ProcessRunner()
        activeRunner = runner
        defer { activeRunner = nil }

        let collector = ProbeCollector()
        let invocation = ArgumentBuilder.probeInvocation(
            url: url,
            settings: settings,
            tools: tools,
            paths: paths,
            proxy: proxy,
            playlist: playlist,
            collectionLimit: collectionLimit
        )

        do {
            let exit = try await runner.run(
                ProcessSpec(
                    executable: invocation.executable,
                    arguments: invocation.arguments,
                    environment: invocation.environment,
                    workingDirectory: invocation.workingDirectory
                ),
                timeout: timeout
            ) { event in
                switch event {
                case .stdoutLine(let line): collector.appendStdout(line)
                case .stderrLine(let line): collector.appendStderr(line)
                }
            }

            if exit.wasCancelled {
                throw ProbeFailure.cancelled
            }
            if !exit.succeeded {
                let error = ErrorClassifier.classify(
                    exitStatus: exit.code,
                    stderrLines: collector.stderrLines(),
                    context: ClassificationContext(isProbe: true)
                ) ?? DownloadError.make(.probeFailure, detail: ErrorClassifier.sanitizedDetail(collector.stderrLines()))
                throw ProbeFailure.downloadError(error)
            }
            guard let data = collector.stdoutData(), !data.isEmpty else {
                throw ProbeFailure.downloadError(
                    .make(.probeFailure, detail: ErrorClassifier.sanitizedDetail(collector.stderrLines()), message: "Penguin couldn’t read this link.")
                )
            }
            do {
                return try ProbeJSON.decode(data, fallbackURL: url)
            } catch {
                throw ProbeFailure.downloadError(
                    .make(.probeFailure, detail: ErrorClassifier.sanitizedDetail(collector.stderrLines()), message: "Penguin got an unexpected response from yt-dlp.")
                )
            }
        } catch let error as ProcessError {
            switch error {
            case .timeout:
                throw ProbeFailure.timeout
            case .spawnFailed:
                throw ProbeFailure.downloadError(.make(.missingDependency, detail: "yt-dlp could not be launched."))
            case .alreadyRunning:
                throw ProbeFailure.downloadError(.make(.unknown, detail: "A probe was already running."))
            }
        }
    }
}

final class ProbeCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var stdout: [String] = []
    private var stderr: [String] = []

    func appendStdout(_ line: String) {
        lock.lock(); stdout.append(line); lock.unlock()
    }

    func appendStderr(_ line: String) {
        lock.lock(); stderr.append(line); lock.unlock()
    }

    func stdoutData() -> Data? {
        lock.lock()
        defer { lock.unlock() }
        return stdout.joined(separator: "\n").data(using: .utf8)
    }

    func stderrLines() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return stderr
    }
}
