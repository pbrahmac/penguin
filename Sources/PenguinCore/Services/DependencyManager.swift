import Foundation

public enum ToolKind: String, Codable, Sendable, CaseIterable, Identifiable {
    case ytDlp
    case ffmpeg
    case ffprobe
    case jsRuntime

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .ytDlp: return "yt-dlp"
        case .ffmpeg: return "FFmpeg"
        case .ffprobe: return "FFprobe"
        case .jsRuntime: return "JavaScript runtime"
        }
    }

    public var executableNames: [String] {
        switch self {
        case .ytDlp: return ["yt-dlp"]
        case .ffmpeg: return ["ffmpeg"]
        case .ffprobe: return ["ffprobe"]
        case .jsRuntime: return ["deno"]
        }
    }

    public var versionArguments: [String] {
        switch self {
        case .ffmpeg, .ffprobe: return ["-version"]
        case .ytDlp, .jsRuntime: return ["--version"]
        }
    }

    public var overrideKeyPath: KeyPath<ToolOverrides, String?> {
        switch self {
        case .ytDlp: return \.ytDlp
        case .ffmpeg: return \.ffmpeg
        case .ffprobe: return \.ffprobe
        case .jsRuntime: return \.jsRuntime
        }
    }
}

public enum ToolSource: String, Codable, Sendable {
    case bundled
    case override
    case discovered
    case missing

    public var title: String {
        switch self {
        case .bundled: return "Bundled"
        case .override: return "Custom"
        case .discovered: return "Found on this Mac"
        case .missing: return "Not found"
        }
    }
}

public struct ToolStatus: Identifiable, Sendable, Equatable {
    public var kind: ToolKind
    public var url: URL?
    public var source: ToolSource
    public var version: String?
    public var issue: String?
    public var architecture: String?

    public var id: ToolKind { kind }

    public init(kind: ToolKind, url: URL? = nil, source: ToolSource, version: String? = nil, issue: String? = nil, architecture: String? = nil) {
        self.kind = kind
        self.url = url
        self.source = source
        self.version = version
        self.issue = issue
        self.architecture = architecture
    }

    public var isUsable: Bool { url != nil }
}

public struct DependencyStatus: Sendable, Equatable {
    public var tools: [ToolKind: ToolStatus]

    public init(tools: [ToolKind: ToolStatus]) {
        self.tools = tools
    }

    public static let empty = DependencyStatus(tools: Dictionary(uniqueKeysWithValues: ToolKind.allCases.map {
        ($0, ToolStatus(kind: $0, source: .missing, issue: "Not checked yet."))
    }))

    public func status(_ kind: ToolKind) -> ToolStatus {
        tools[kind] ?? ToolStatus(kind: kind, source: .missing)
    }

    public var ytDlpReady: Bool { status(.ytDlp).isUsable }

    public var resolvedTools: ResolvedTools? {
        guard let ytDlp = status(.ytDlp).url else { return nil }
        let ffmpeg = status(.ffmpeg).url
        let ffprobe = status(.ffprobe).url
        let runtime = status(.jsRuntime).url
        return ResolvedTools(
            ytDlp: ytDlp,
            ffmpeg: ffmpeg,
            ffprobe: ffprobe,
            jsRuntime: runtime,
            jsRuntimeName: "deno",
            ytDlpVersion: status(.ytDlp).version,
            ffmpegVersion: status(.ffmpeg).version,
            jsRuntimeVersion: status(.jsRuntime).version
        )
    }

    public var ffmpegPairIsConsistent: Bool {
        guard let ffmpeg = status(.ffmpeg).url, let ffprobe = status(.ffprobe).url else { return false }
        return ffmpeg.deletingLastPathComponent().standardizedFileURL == ffprobe.deletingLastPathComponent().standardizedFileURL
    }
}

/// Resolves bundled tools, explicit user overrides, then explicit discovery
/// locations. It never uses the process PATH as trusted configuration.
public actor DependencyManager {
    private let paths: PenguinPaths
    private let toolsDirectory: URL
    private let fileManager: FileManager
    private var versionCache: [String: String] = [:]
    private var loginShellDirectories: [URL]?

    public init(paths: PenguinPaths, toolsDirectory: URL, fileManager: FileManager = .default) {
        self.paths = paths
        self.toolsDirectory = toolsDirectory
        self.fileManager = fileManager
    }

    public func resolve(settings: Settings) async -> DependencyStatus {
        let extraDirectories = await loginShellSearchDirectories()
        var statuses: [ToolKind: ToolStatus] = [:]

        for kind in ToolKind.allCases {
            statuses[kind] = await resolve(kind: kind, settings: settings, extraDirectories: extraDirectories)
        }

        // Treat ffmpeg/ffprobe as a pair when an override for one implies the
        // sibling. Never silently cross builds.
        if let ffmpeg = statuses[.ffmpeg], ffmpeg.url != nil,
           statuses[.ffprobe]?.url == nil,
           let ffmpegURL = ffmpeg.url {
            let sibling = ffmpegURL.deletingLastPathComponent().appendingPathComponent("ffprobe")
            if let validated = await validate(kind: .ffprobe, candidate: sibling) {
                statuses[.ffprobe] = validated
            }
        }
        if let ffprobe = statuses[.ffprobe], ffprobe.url != nil,
           statuses[.ffmpeg]?.url == nil,
           let ffprobeURL = ffprobe.url {
            let sibling = ffprobeURL.deletingLastPathComponent().appendingPathComponent("ffmpeg")
            if let validated = await validate(kind: .ffmpeg, candidate: sibling) {
                statuses[.ffmpeg] = validated
            }
        }

        return DependencyStatus(tools: statuses)
    }

    public func clearVersionCache() {
        versionCache.removeAll()
    }

    public func loginShellDirectoriesForTesting() async -> [URL] {
        await loginShellSearchDirectories()
    }

    private func resolve(kind: ToolKind, settings: Settings, extraDirectories: [URL]) async -> ToolStatus {
        if let overridePath = settings.toolOverrides[keyPath: kind.overrideKeyPath], !overridePath.isEmpty {
            let url = URL(fileURLWithPath: overridePath)
            if let status = await validate(kind: kind, candidate: url) {
                return status
            }
            return ToolStatus(
                kind: kind,
                source: .override,
                issue: "The custom path isn’t a usable Apple Silicon executable. Choose another file or reset to Automatic."
            )
        }

        for candidate in bundledCandidates(for: kind) {
            if let status = await validate(kind: kind, candidate: candidate) {
                return status
            }
        }

        for directory in discoveryDirectories(extra: extraDirectories) {
            for name in kind.executableNames {
                let candidate = directory.appendingPathComponent(name)
                if let status = await validate(kind: kind, candidate: candidate) {
                    var discovered = status
                    discovered.source = .discovered
                    return discovered
                }
            }
        }

        let issue: String
        switch kind {
        case .ytDlp:
            issue = "yt-dlp wasn’t found. Run scripts/fetch-tools.sh for a development build, or choose a custom executable."
        case .ffmpeg:
            issue = "FFmpeg wasn’t found. Merging separate video/audio streams and audio conversion need it."
        case .ffprobe:
            issue = "FFprobe wasn’t found. Penguin uses it to verify the actual output container and codecs."
        case .jsRuntime:
            issue = "No JavaScript runtime was found. Some sites, including YouTube, need one."
        }
        return ToolStatus(kind: kind, source: .missing, issue: issue)
    }

    private func bundledCandidates(for kind: ToolKind) -> [URL] {
        switch kind {
        case .ytDlp:
            return [toolsDirectory.appendingPathComponent("yt-dlp/yt-dlp_macos")]
        case .ffmpeg:
            return [
                toolsDirectory.appendingPathComponent("bin/ffmpeg"),
                toolsDirectory.appendingPathComponent("ffmpeg")
            ]
        case .ffprobe:
            return [
                toolsDirectory.appendingPathComponent("bin/ffprobe"),
                toolsDirectory.appendingPathComponent("ffprobe")
            ]
        case .jsRuntime:
            return [
                toolsDirectory.appendingPathComponent("bin/deno"),
                toolsDirectory.appendingPathComponent("deno")
            ]
        }
    }

    private func discoveryDirectories(extra: [URL]) -> [URL] {
        var directories: [URL] = [
            URL(fileURLWithPath: "/opt/homebrew/bin", isDirectory: true),
            URL(fileURLWithPath: "/usr/local/bin", isDirectory: true),
            fileManager.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin", isDirectory: true),
            fileManager.homeDirectoryForCurrentUser.appendingPathComponent("bin", isDirectory: true)
        ]
        directories.append(contentsOf: extra)
        var seen: Set<String> = []
        return directories.filter { directory in
            let path = directory.standardizedFileURL.path
            guard !seen.contains(path) else { return false }
            seen.insert(path)
            var isDirectory: ObjCBool = false
            return fileManager.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
        }
    }

    private func validate(kind: ToolKind, candidate: URL) async -> ToolStatus? {
        let url = candidate.resolvingSymlinksInPath().standardizedFileURL
        guard fileManager.fileExists(atPath: url.path) else { return nil }
        var isDirectory: ObjCBool = false
        fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory)
        guard !isDirectory.boolValue else { return nil }
        guard fileManager.isExecutableFile(atPath: url.path) else {
            return ToolStatus(kind: kind, url: nil, source: .discovered, issue: "The file exists but isn’t executable.")
        }

        let machO = MachOInspector.inspect(url)
        if machO.isMachO {
            guard machO.architectures.contains("arm64") else {
                let archs = machO.architectures.sorted().joined(separator: ", ")
                return ToolStatus(
                    kind: kind,
                    url: nil,
                    source: .discovered,
                    issue: "This is an \(archs.isEmpty ? "incompatible" : archs) binary. Penguin needs an arm64 build and won’t run it under Rosetta."
                )
            }
        }
        // Non-Mach-O executables are allowed for test doubles and scripts; real
        // tools are Mach-O. Architecture is still checked when present.

        let version = await versionString(for: kind, executable: url)
        guard version != nil else {
            return ToolStatus(
                kind: kind,
                url: nil,
                source: .discovered,
                issue: "The executable couldn’t report a version. It may be damaged or incompatible."
            )
        }
        return ToolStatus(
            kind: kind,
            url: url,
            source: .bundled,
            version: version,
            architecture: machO.architectures.sorted().joined(separator: ", ")
        )
    }

    private func versionString(for kind: ToolKind, executable: URL) async -> String? {
        let key = executable.path
        if let cached = versionCache[key] { return cached }

        let collector = LineCollector()
        let runner = ProcessRunner()
        let invocation = ArgumentBuilder.versionCheckInvocation(
            executable: executable,
            paths: paths,
            arguments: kind.versionArguments
        )
        do {
            let exit = try await runner.run(
                ProcessSpec(
                    executable: invocation.executable,
                    arguments: invocation.arguments,
                    environment: invocation.environment,
                    workingDirectory: invocation.workingDirectory
                ),
                timeout: .seconds(10)
            ) { event in
                if case .stdoutLine(let line) = event { collector.append(line) }
            }
            guard exit.succeeded, let line = collector.firstNonEmptyLine() else { return nil }
            let version = Sanitize.displayText(line, maxLength: 200)
            versionCache[key] = version
            return version
        } catch {
            return nil
        }
    }

    private func loginShellSearchDirectories() async -> [URL] {
        if let loginShellDirectories { return loginShellDirectories }
        let collector = LineCollector()
        let runner = ProcessRunner()
        let spec = ProcessSpec(
            executable: URL(fileURLWithPath: "/bin/zsh"),
            arguments: ["-lc", "print -rn -- \"$PATH\""],
            environment: ArgumentBuilder.childEnvironment(paths: paths),
            workingDirectory: paths.tempDirectory
        )
        var directories: [URL] = []
        do {
            _ = try await runner.run(spec, timeout: .seconds(3)) { event in
                if case .stdoutLine(let line) = event { collector.append(line) }
            }
            let output = collector.joined().trimmingCharacters(in: .whitespacesAndNewlines)
            let path = output.split(separator: "\n").last.map(String.init) ?? output
            directories = path.split(separator: ":").compactMap { component in
                let value = String(component)
                guard value.hasPrefix("/") else { return nil }
                return URL(fileURLWithPath: value, isDirectory: true)
            }
        } catch {
            directories = []
        }
        loginShellDirectories = directories
        return directories
    }
}

final class LineCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [String] = []

    func append(_ line: String) {
        lock.lock()
        lines.append(line)
        lock.unlock()
    }

    func joined() -> String {
        lock.lock()
        defer { lock.unlock() }
        return lines.joined(separator: "\n")
    }

    func firstNonEmptyLine() -> String? {
        lock.lock()
        defer { lock.unlock() }
        return lines.first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
    }
}
