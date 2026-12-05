import Foundation

public struct MediaFileInfo: Sendable, Equatable {
    public var container: String?
    public var videoCodec: String?
    public var audioCodec: String?
    public var durationSeconds: Double?
    public var bytes: Int64?
    public var mayNotPlayInQuickTime: Bool

    public init(
        container: String? = nil,
        videoCodec: String? = nil,
        audioCodec: String? = nil,
        durationSeconds: Double? = nil,
        bytes: Int64? = nil,
        mayNotPlayInQuickTime: Bool = false
    ) {
        self.container = container
        self.videoCodec = videoCodec
        self.audioCodec = audioCodec
        self.durationSeconds = durationSeconds
        self.bytes = bytes
        self.mayNotPlayInQuickTime = mayNotPlayInQuickTime
    }

    /// Reports what was actually produced. A `.mp4` extension is never assumed
    /// to mean an MP4 container.
    public static func make(container: String?, videoCodec: String?, audioCodec: String?, duration: Double?, bytes: Int64?) -> MediaFileInfo {
        let normalizedContainer = container?.split(separator: ",").map(String.init).first
        let video = videoCodec?.lowercased()
        let audio = audioCodec?.lowercased()
        let containerLower = normalizedContainer?.lowercased() ?? ""

        var mayNotPlay = false
        if let video {
            mayNotPlay = !(video == "h264" && ["mp4", "mov", "m4v"].contains(containerLower))
        } else if let audio {
            mayNotPlay = !["mp4", "m4a", "mov", "mp3", "flac", "wav", "alac"].contains(containerLower)
                && !["aac", "mp3", "alac", "flac", "pcm_s16le", "pcm_s24le"].contains(audio)
        }
        return MediaFileInfo(
            container: normalizedContainer,
            videoCodec: videoCodec,
            audioCodec: audioCodec,
            durationSeconds: duration,
            bytes: bytes,
            mayNotPlayInQuickTime: mayNotPlay
        )
    }
}

/// Inspects the actual downloaded file with ffprobe. Inspection is best-effort:
/// a missing or broken ffprobe never turns a successful download into a failure.
public actor MediaInspector {
    private let paths: PenguinPaths

    public init(paths: PenguinPaths) {
        self.paths = paths
    }

    public func inspect(file: URL, ffprobe: URL?) async -> MediaFileInfo? {
        guard let ffprobe else { return nil }
        let collector = LineCollector()
        let runner = ProcessRunner()
        let spec = ProcessSpec(
            executable: ffprobe,
            arguments: [
                "-v", "error",
                "-print_format", "json",
                "-show_format",
                "-show_streams",
                file.path
            ],
            environment: ArgumentBuilder.childEnvironment(paths: paths),
            workingDirectory: paths.tempDirectory
        )
        do {
            let exit = try await runner.run(spec, timeout: .seconds(20)) { event in
                if case .stdoutLine(let line) = event { collector.append(line) }
            }
            guard exit.succeeded else { return nil }
            guard let data = collector.joined().data(using: .utf8) else { return nil }
            return Self.decode(data)
        } catch {
            return nil
        }
    }

    static func decode(_ data: Data) -> MediaFileInfo? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let format = object["format"] as? [String: Any]
        let streams = (object["streams"] as? [[String: Any]]) ?? []
        let video = streams.first { ($0["codec_type"] as? String) == "video" }
        let audio = streams.first { ($0["codec_type"] as? String) == "audio" }
        let size: Int64? = {
            if let string = format?["size"] as? String { return Int64(string) }
            if let number = format?["size"] as? NSNumber { return number.int64Value }
            return nil
        }()
        let duration: Double? = {
            if let string = format?["duration"] as? String { return Double(string) }
            if let number = format?["duration"] as? NSNumber { return number.doubleValue }
            return nil
        }()
        return MediaFileInfo.make(
            container: format?["format_name"] as? String,
            videoCodec: video?["codec_name"] as? String,
            audioCodec: audio?["codec_name"] as? String,
            duration: duration,
            bytes: size
        )
    }
}
