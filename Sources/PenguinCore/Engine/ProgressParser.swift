import Foundation

public struct DownloadProgressRecord: Sendable, Equatable {
    public var status: String?
    public var downloadedBytes: Int64?
    public var totalBytes: Int64?
    public var totalBytesEstimate: Int64?
    public var fraction: Double?
    public var speedBytesPerSecond: Double?
    public var etaSeconds: Int?
    public var elapsedSeconds: Double?
    public var filename: String?
    public var temporaryFilename: String?

    public init(
        status: String? = nil,
        downloadedBytes: Int64? = nil,
        totalBytes: Int64? = nil,
        totalBytesEstimate: Int64? = nil,
        fraction: Double? = nil,
        speedBytesPerSecond: Double? = nil,
        etaSeconds: Int? = nil,
        elapsedSeconds: Double? = nil,
        filename: String? = nil,
        temporaryFilename: String? = nil
    ) {
        self.status = status
        self.downloadedBytes = downloadedBytes
        self.totalBytes = totalBytes
        self.totalBytesEstimate = totalBytesEstimate
        self.fraction = fraction
        self.speedBytesPerSecond = speedBytesPerSecond
        self.etaSeconds = etaSeconds
        self.elapsedSeconds = elapsedSeconds
        self.filename = filename
        self.temporaryFilename = temporaryFilename
    }
}

public struct PostProcessRecord: Sendable, Equatable {
    public var status: String?
    public var postprocessor: String?
    public var detail: String?

    public init(status: String? = nil, postprocessor: String? = nil, detail: String? = nil) {
        self.status = status
        self.postprocessor = postprocessor
        self.detail = detail
    }
}

public enum MachineRecord: Sendable, Equatable {
    case download(DownloadProgressRecord)
    case postprocess(PostProcessRecord)
    case outputPath(String)
}

/// One status update from the ffmpeg process that yt-dlp uses for ranged
/// (clipped) downloads. ffmpeg writes `frame=… time=… speed=… elapsed=…` to
/// stderr, separated by carriage returns; no yt-dlp progress record exists for
/// this phase, so this is the only incremental signal.
public struct FFmpegProgress: Sendable, Equatable {
    /// Output media time in seconds, from zero to the clip length.
    public var mediaSeconds: Double
    /// Encoding speed relative to real time, e.g. `1.04` for `speed=1.04x`.
    public var speed: Double?
    public var elapsedSeconds: Double?

    public init(mediaSeconds: Double, speed: Double? = nil, elapsedSeconds: Double? = nil) {
        self.mediaSeconds = mediaSeconds
        self.speed = speed
        self.elapsedSeconds = elapsedSeconds
    }
}

public enum FFmpegProgressParser {
    /// Parses only ffmpeg status lines. Metadata blocks (`creation_time`, …)
    /// and `time=N/A` are rejected.
    public static func parse(_ line: String) -> FFmpegProgress? {
        guard line.contains("frame=") || line.contains("size=") else { return nil }
        var media: Double?
        var speed: Double?
        var elapsed: Double?
        for token in line.split(whereSeparator: { $0 == " " || $0 == "\t" }) {
            if token.hasPrefix("time=") {
                media = seconds(String(token.dropFirst(5)))
            } else if token.hasPrefix("speed=") {
                let raw = token.dropFirst(6)
                if raw.hasSuffix("x") { speed = Double(raw.dropLast()) }
            } else if token.hasPrefix("elapsed=") {
                elapsed = seconds(String(token.dropFirst(8)))
            }
        }
        guard let media else { return nil }
        return FFmpegProgress(mediaSeconds: media, speed: speed, elapsedSeconds: elapsed)
    }

    private static func seconds(_ raw: String) -> Double? {
        let parts = raw.split(separator: ":")
        guard parts.count == 3,
              let hours = Double(parts[0]),
              let minutes = Double(parts[1]),
              let seconds = Double(parts[2]) else { return nil }
        return hours * 3600 + minutes * 60 + seconds
    }
}

/// Parses only lines carrying the current run's nonce and a known record tag.
/// Everything else is untrusted text (kept for error classification, never for
/// state changes).
public struct ProgressParser: Sendable {
    public let nonce: String

    public init(nonce: String) {
        self.nonce = nonce
    }

    public func parse(_ rawLine: String) -> MachineRecord? {
        var line = rawLine
        if line.hasSuffix("\n") { line.removeLast() }
        if line.hasSuffix("\r") { line.removeLast() }
        guard line.hasPrefix(nonce) else { return nil }
        let remainder = line.dropFirst(nonce.count)
        if remainder.hasPrefix("path ") {
            let path = String(remainder.dropFirst(5)).trimmingCharacters(in: .whitespaces)
            return path.isEmpty ? nil : .outputPath(path)
        }
        if remainder.hasPrefix("dl ") {
            return decodeDownload(String(remainder.dropFirst(3)))
        }
        if remainder.hasPrefix("pp ") {
            return decodePostProcess(String(remainder.dropFirst(3)))
        }
        return nil
    }

    private func decodeDownload(_ json: String) -> MachineRecord? {
        guard let object = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any] else {
            return nil
        }
        let downloaded = int64(object["downloaded_bytes"])
        let total = int64(object["total_bytes"])
        let estimate = int64(object["total_bytes_estimate"])
        var fraction: Double?
        if let percent = double(object["_percent"]) {
            fraction = percent / 100.0
        } else if let downloaded, let total, total > 0 {
            fraction = Double(downloaded) / Double(total)
        }
        if let status = object["status"] as? String, status == "finished" {
            fraction = 1.0
        }
        if let value = fraction {
            fraction = min(max(value, 0), 1)
        }
        let record = DownloadProgressRecord(
            status: object["status"] as? String,
            downloadedBytes: downloaded,
            totalBytes: total,
            totalBytesEstimate: estimate,
            fraction: fraction,
            speedBytesPerSecond: double(object["speed"]),
            etaSeconds: int(object["eta"]),
            elapsedSeconds: double(object["elapsed"]),
            filename: (object["filename"] as? String).map { Sanitize.displayText($0, maxLength: 1_024) },
            temporaryFilename: (object["tmpfilename"] as? String).map { Sanitize.displayText($0, maxLength: 1_024) }
        )
        return .download(record)
    }

    private func decodePostProcess(_ json: String) -> MachineRecord? {
        guard let object = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any] else {
            return nil
        }
        let record = PostProcessRecord(
            status: object["status"] as? String,
            postprocessor: (object["postprocessor"] as? String).map { Sanitize.displayText($0, maxLength: 100) },
            detail: (object["_default_template"] as? String).map { Sanitize.displayText($0, maxLength: 300) }
        )
        return .postprocess(record)
    }

    private func int64(_ value: Any?) -> Int64? {
        if let number = value as? NSNumber { return number.int64Value }
        if let string = value as? String { return Int64(string) }
        return nil
    }

    private func int(_ value: Any?) -> Int? {
        if let number = value as? NSNumber { return number.intValue }
        if let string = value as? String { return Int(string) }
        return nil
    }

    private func double(_ value: Any?) -> Double? {
        if let number = value as? NSNumber { return number.doubleValue }
        if let string = value as? String { return Double(string) }
        return nil
    }
}
