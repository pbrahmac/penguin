import Foundation

public enum HistoryOutcome: String, Codable, Sendable {
    case completed
    case completedWithFailures
    case failed
    case cancelled
    case interrupted
}

public struct HistoryEntry: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public var jobID: UUID
    public var title: String
    public var host: String
    public var outputPath: String?
    public var mediaID: String?
    public var mode: MediaMode
    public var clip: ClipRange?
    public var completedAt: Date
    public var outcome: HistoryOutcome
    public var container: String?
    public var videoCodec: String?
    public var audioCodec: String?
    public var fileBytes: Int64?
    public var mayNotPlayInQuickTime: Bool
    public var errorSummary: String?

    public init(
        id: UUID = UUID(),
        jobID: UUID,
        title: String,
        host: String,
        outputPath: String? = nil,
        mediaID: String? = nil,
        mode: MediaMode,
        clip: ClipRange? = nil,
        completedAt: Date = Date(),
        outcome: HistoryOutcome,
        container: String? = nil,
        videoCodec: String? = nil,
        audioCodec: String? = nil,
        fileBytes: Int64? = nil,
        mayNotPlayInQuickTime: Bool = false,
        errorSummary: String? = nil
    ) {
        self.id = id
        self.jobID = jobID
        self.title = title
        self.host = host
        self.outputPath = outputPath
        self.mediaID = mediaID
        self.mode = mode
        self.clip = clip
        self.completedAt = completedAt
        self.outcome = outcome
        self.container = container
        self.videoCodec = videoCodec
        self.audioCodec = audioCodec
        self.fileBytes = fileBytes
        self.mayNotPlayInQuickTime = mayNotPlayInQuickTime
        self.errorSummary = errorSummary
    }

    public static let retentionLimit = 200

    public var fileExists: Bool {
        guard let outputPath else { return false }
        return FileManager.default.fileExists(atPath: outputPath)
    }

    /// True when the entry's output was deleted. A missing output folder is
    /// treated as unavailable, not as deletion, so unplugged drives keep their
    /// history until they are mounted again.
    public var outputFileIsMissing: Bool {
        OutputFileAvailability.isMissing(outputPath)
    }

    private enum CodingKeys: String, CodingKey {
        case id, jobID, title, host, outputPath, mediaID, mode, clip, completedAt, outcome
        case container, videoCodec, audioCodec, fileBytes, mayNotPlayInQuickTime, errorSummary
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        jobID = try container.decode(UUID.self, forKey: .jobID)
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? "Download"
        host = try container.decodeIfPresent(String.self, forKey: .host) ?? "unknown"
        outputPath = try container.decodeIfPresent(String.self, forKey: .outputPath)
        mediaID = try container.decodeIfPresent(String.self, forKey: .mediaID)
        mode = try container.decodeIfPresent(MediaMode.self, forKey: .mode) ?? .video
        clip = try container.decodeIfPresent(ClipRange.self, forKey: .clip)
        completedAt = try container.decodeIfPresent(Date.self, forKey: .completedAt) ?? Date()
        outcome = try container.decodeIfPresent(HistoryOutcome.self, forKey: .outcome) ?? .completed
        self.container = try container.decodeIfPresent(String.self, forKey: .container)
        videoCodec = try container.decodeIfPresent(String.self, forKey: .videoCodec)
        audioCodec = try container.decodeIfPresent(String.self, forKey: .audioCodec)
        fileBytes = try container.decodeIfPresent(Int64.self, forKey: .fileBytes)
        mayNotPlayInQuickTime = try container.decodeIfPresent(Bool.self, forKey: .mayNotPlayInQuickTime) ?? false
        errorSummary = try container.decodeIfPresent(String.self, forKey: .errorSummary)
    }
}

public struct HistoryEnvelope: Codable, Sendable, Equatable {
    public var schemaVersion: Int
    public var entries: [HistoryEntry]

    public init(schemaVersion: Int = 1, entries: [HistoryEntry] = []) {
        self.schemaVersion = schemaVersion
        self.entries = entries
    }
}
