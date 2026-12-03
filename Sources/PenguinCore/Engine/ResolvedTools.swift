import Foundation

public struct ResolvedTools: Sendable, Equatable {
    public var ytDlp: URL
    public var ffmpeg: URL?
    public var ffprobe: URL?
    public var jsRuntime: URL?
    /// Runtime name passed to yt-dlp, e.g. "deno".
    public var jsRuntimeName: String
    public var ytDlpVersion: String?
    public var ffmpegVersion: String?
    public var jsRuntimeVersion: String?

    public init(
        ytDlp: URL,
        ffmpeg: URL? = nil,
        ffprobe: URL? = nil,
        jsRuntime: URL? = nil,
        jsRuntimeName: String = "deno",
        ytDlpVersion: String? = nil,
        ffmpegVersion: String? = nil,
        jsRuntimeVersion: String? = nil
    ) {
        self.ytDlp = ytDlp
        self.ffmpeg = ffmpeg
        self.ffprobe = ffprobe
        self.jsRuntime = jsRuntime
        self.jsRuntimeName = jsRuntimeName
        self.ytDlpVersion = ytDlpVersion
        self.ffmpegVersion = ffmpegVersion
        self.jsRuntimeVersion = jsRuntimeVersion
    }

    public var ffmpegDirectory: URL? {
        ffmpeg?.deletingLastPathComponent()
    }

    public var canMergeOrConvert: Bool {
        ffmpeg != nil && ffprobe != nil
    }
}

public struct DownloadInvocation: Sendable, Equatable {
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

public enum Nonce {
    /// A per-run random token. Machine-readable lines are accepted only when
    /// they carry this exact token, so media-controlled text cannot forge
    /// progress or output-path records.
    public static func generate() -> String {
        var generator = SystemRandomNumberGenerator()
        let bytes = (0..<16).map { _ in UInt8.random(in: 0...255, using: &generator) }
        return "PENGUIN" + bytes.map { String(format: "%02X", $0) }.joined()
    }
}
