import Foundation

public enum JobKind: String, Codable, Sendable {
    case single
    case collection
    case collectionItem
}

public enum JobState: String, Codable, Sendable, CaseIterable {
    case queued
    case probing
    case awaitingConfirmation
    case downloading
    case processing
    case completed
    case completedWithFailures
    case failed
    case cancelling
    case cancelled
    case interrupted

    public var isTerminal: Bool {
        switch self {
        case .completed, .completedWithFailures, .failed, .cancelled, .interrupted:
            return true
        default:
            return false
        }
    }

    public var isActive: Bool {
        self == .probing || self == .downloading || self == .processing || self == .cancelling
    }

    public var title: String {
        switch self {
        case .queued: return "Queued"
        case .probing: return "Checking link"
        case .awaitingConfirmation: return "Needs confirmation"
        case .downloading: return "Downloading"
        case .processing: return "Finishing"
        case .completed: return "Completed"
        case .completedWithFailures: return "Completed with failures"
        case .failed: return "Failed"
        case .cancelling: return "Cancelling"
        case .cancelled: return "Cancelled"
        case .interrupted: return "Interrupted"
        }
    }

    /// Explicit transition table (PLAN §6.3). Every state change in
    /// DownloadManager is validated against this.
    public func canTransition(to newState: JobState) -> Bool {
        if self == newState { return true }
        switch self {
        case .queued:
            // Collection items and confirmed previews go straight to download;
            // top-level links probe first. A cached probe can still raise a
            // duplicate or disk-space confirmation before the download starts.
            return [.probing, .downloading, .processing, .awaitingConfirmation, .cancelled, .interrupted].contains(newState)
        case .probing:
            return [.awaitingConfirmation, .downloading, .processing, .failed, .cancelled, .interrupted].contains(newState)
        case .awaitingConfirmation:
            return [.queued, .downloading, .failed, .cancelled, .interrupted].contains(newState)
        case .downloading:
            return [.processing, .completed, .completedWithFailures, .failed, .cancelling, .cancelled, .interrupted].contains(newState)
        case .processing:
            return [.completed, .failed, .cancelled, .interrupted].contains(newState)
        case .cancelling:
            // A clean exit is still cancellation; a failure while cancelling is
            // reported as cancelled, never as completed.
            return [.cancelled, .interrupted].contains(newState)
        case .completed, .completedWithFailures, .failed, .cancelled, .interrupted:
            return false
        }
    }
}

public enum ProgressStage: String, Codable, Sendable {
    case probing
    case downloading
    /// A clipped download. Ranged sources are cut by the ffmpeg downloader,
    /// which reports a finished record rather than incremental progress.
    case cutting
    case postprocessing
    case finished
}

public struct ProgressSnapshot: Codable, Sendable, Equatable {
    public var stage: ProgressStage
    public var downloadedBytes: Int64?
    public var totalBytes: Int64?
    public var fraction: Double?
    public var speedBytesPerSecond: Double?
    public var etaSeconds: Int?
    public var elapsedSeconds: Double?
    public var detail: String?

    public init(
        stage: ProgressStage,
        downloadedBytes: Int64? = nil,
        totalBytes: Int64? = nil,
        fraction: Double? = nil,
        speedBytesPerSecond: Double? = nil,
        etaSeconds: Int? = nil,
        elapsedSeconds: Double? = nil,
        detail: String? = nil
    ) {
        self.stage = stage
        self.downloadedBytes = downloadedBytes
        self.totalBytes = totalBytes
        self.fraction = fraction
        self.speedBytesPerSecond = speedBytesPerSecond
        self.etaSeconds = etaSeconds
        self.elapsedSeconds = elapsedSeconds
        self.detail = detail
    }

    public var isIndeterminate: Bool {
        fraction == nil || stage == .probing
    }

    /// A conservative display fraction that never claims completion before the
    /// final file is verified.
    public var displayFraction: Double? {
        guard let fraction else { return nil }
        return min(max(fraction, 0), 0.999)
    }
}

public struct CollectionPlan: Codable, Sendable, Equatable {
    public var requestedLimit: Int
    public var detectedEntryCount: Int?
    public var truncated: Bool
    public var confirmed: Bool
    public var totalChildren: Int
    public var completedChildren: Int
    public var failedChildren: Int

    public init(
        requestedLimit: Int = 10,
        detectedEntryCount: Int? = nil,
        truncated: Bool = false,
        confirmed: Bool = false,
        totalChildren: Int = 0,
        completedChildren: Int = 0,
        failedChildren: Int = 0
    ) {
        self.requestedLimit = requestedLimit
        self.detectedEntryCount = detectedEntryCount
        self.truncated = truncated
        self.confirmed = confirmed
        self.totalChildren = totalChildren
        self.completedChildren = completedChildren
        self.failedChildren = failedChildren
    }
}

public enum PendingConfirmation: String, Codable, Sendable {
    case preview
    case collection
    case playlistContainer
    case duplicate
    case lowDiskSpace
}

public struct Job: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public var parentID: UUID?
    public var urlString: String
    public var kind: JobKind
    public var mode: MediaMode
    public var preset: VideoPreset
    public var maxHeight: Int?
    public var audioFormat: AudioFormat
    /// A fixed timestamp range for a single video or its audio. Nil means the
    /// whole item. The range never changes once the download starts.
    public var clip: ClipRange?
    /// An explicit download folder, set only by a `penguin://destination=`
    /// link. Nil means the Settings destination is used at download time (so
    /// changing Settings still affects ordinary queued jobs).
    public var destinationFolder: String?
    public var state: JobState
    public var createdAt: Date
    public var updatedAt: Date
    public var startedAt: Date?
    public var finishedAt: Date?

    // Preview metadata
    public var title: String?
    public var uploader: String?
    public var duration: Double?
    public var thumbnailURLString: String?
    public var mediaID: String?
    public var extractor: String?
    public var webpageURLString: String?
    public var estimatedBytes: Int64?

    // Transfer state
    public var progress: ProgressSnapshot?
    public var outputPath: String?
    public var outputContainer: String?
    public var videoCodec: String?
    public var audioCodec: String?
    public var outputFileBytes: Int64?
    public var mayNotPlayInQuickTime: Bool
    public var warnings: [String]

    // Errors and confirmation
    public var error: DownloadError?
    public var pendingConfirmation: PendingConfirmation?
    public var previewConfirmed: Bool
    public var collection: CollectionPlan?
    public var childIDs: [UUID]
    public var retryOf: UUID?
    /// How many times Penguin retried this job on its own for a transient error.
    public var automaticRetryCount: Int
    public var tempDirectoryName: String

    public init(
        id: UUID = UUID(),
        parentID: UUID? = nil,
        urlString: String,
        kind: JobKind = .single,
        mode: MediaMode = .video,
        preset: VideoPreset = .compatible,
        maxHeight: Int? = 1080,
        audioFormat: AudioFormat = .m4a,
        clip: ClipRange? = nil,
        destinationFolder: String? = nil,
        state: JobState = .queued,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        startedAt: Date? = nil,
        finishedAt: Date? = nil,
        title: String? = nil,
        uploader: String? = nil,
        duration: Double? = nil,
        thumbnailURLString: String? = nil,
        mediaID: String? = nil,
        extractor: String? = nil,
        webpageURLString: String? = nil,
        estimatedBytes: Int64? = nil,
        progress: ProgressSnapshot? = nil,
        outputPath: String? = nil,
        outputContainer: String? = nil,
        videoCodec: String? = nil,
        audioCodec: String? = nil,
        outputFileBytes: Int64? = nil,
        mayNotPlayInQuickTime: Bool = false,
        warnings: [String] = [],
        error: DownloadError? = nil,
        pendingConfirmation: PendingConfirmation? = nil,
        previewConfirmed: Bool = false,
        collection: CollectionPlan? = nil,
        childIDs: [UUID] = [],
        retryOf: UUID? = nil,
        automaticRetryCount: Int = 0,
        tempDirectoryName: String? = nil
    ) {
        self.id = id
        self.parentID = parentID
        self.urlString = urlString
        self.kind = kind
        self.mode = mode
        self.preset = preset
        self.maxHeight = maxHeight
        self.audioFormat = audioFormat
        self.clip = clip
        self.destinationFolder = destinationFolder
        self.state = state
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.title = title
        self.uploader = uploader
        self.duration = duration
        self.thumbnailURLString = thumbnailURLString
        self.mediaID = mediaID
        self.extractor = extractor
        self.webpageURLString = webpageURLString
        self.estimatedBytes = estimatedBytes
        self.progress = progress
        self.outputPath = outputPath
        self.outputContainer = outputContainer
        self.videoCodec = videoCodec
        self.audioCodec = audioCodec
        self.outputFileBytes = outputFileBytes
        self.mayNotPlayInQuickTime = mayNotPlayInQuickTime
        self.warnings = warnings
        self.error = error
        self.pendingConfirmation = pendingConfirmation
        self.previewConfirmed = previewConfirmed
        self.collection = collection
        self.childIDs = childIDs
        self.retryOf = retryOf
        self.automaticRetryCount = automaticRetryCount
        self.tempDirectoryName = tempDirectoryName ?? id.uuidString.lowercased()
    }

    /// The folder this job downloads to: its explicit destination when a
    /// link set one, otherwise the current Settings destination.
    public func resolvedDestinationFolder(settings: Settings) -> String {
        destinationFolder ?? settings.destinationFolder
    }

    public func resolvedDestinationURL(settings: Settings) -> URL {
        URL(fileURLWithPath: resolvedDestinationFolder(settings: settings), isDirectory: true)
    }

    public var displayTitle: String {
        if let title, !title.isEmpty { return title }
        if let host = URLComponents(string: urlString)?.host { return host }
        return urlString
    }

    public var isCollectionItem: Bool { kind == .collectionItem }

    private enum CodingKeys: String, CodingKey {
        case id, parentID, urlString, kind, mode, preset, maxHeight, audioFormat, clip, destinationFolder, state
        case createdAt, updatedAt, startedAt, finishedAt, title, uploader, duration
        case thumbnailURLString, mediaID, extractor, webpageURLString, estimatedBytes
        case progress, outputPath, outputContainer, videoCodec, audioCodec, outputFileBytes
        case mayNotPlayInQuickTime, warnings, error, pendingConfirmation, previewConfirmed, collection, childIDs
        case retryOf, automaticRetryCount, tempDirectoryName
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        parentID = try container.decodeIfPresent(UUID.self, forKey: .parentID)
        urlString = try container.decode(String.self, forKey: .urlString)
        kind = try container.decodeIfPresent(JobKind.self, forKey: .kind) ?? .single
        mode = try container.decodeIfPresent(MediaMode.self, forKey: .mode) ?? .video
        preset = try container.decodeIfPresent(VideoPreset.self, forKey: .preset) ?? .compatible
        maxHeight = try container.decodeIfPresent(Int.self, forKey: .maxHeight)
        audioFormat = try container.decodeIfPresent(AudioFormat.self, forKey: .audioFormat) ?? .m4a
        clip = try container.decodeIfPresent(ClipRange.self, forKey: .clip)
        destinationFolder = try container.decodeIfPresent(String.self, forKey: .destinationFolder)
        state = try container.decodeIfPresent(JobState.self, forKey: .state) ?? .queued
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()
        startedAt = try container.decodeIfPresent(Date.self, forKey: .startedAt)
        finishedAt = try container.decodeIfPresent(Date.self, forKey: .finishedAt)
        title = try container.decodeIfPresent(String.self, forKey: .title)
        uploader = try container.decodeIfPresent(String.self, forKey: .uploader)
        duration = try container.decodeIfPresent(Double.self, forKey: .duration)
        thumbnailURLString = try container.decodeIfPresent(String.self, forKey: .thumbnailURLString)
        mediaID = try container.decodeIfPresent(String.self, forKey: .mediaID)
        extractor = try container.decodeIfPresent(String.self, forKey: .extractor)
        webpageURLString = try container.decodeIfPresent(String.self, forKey: .webpageURLString)
        estimatedBytes = try container.decodeIfPresent(Int64.self, forKey: .estimatedBytes)
        progress = try container.decodeIfPresent(ProgressSnapshot.self, forKey: .progress)
        outputPath = try container.decodeIfPresent(String.self, forKey: .outputPath)
        outputContainer = try container.decodeIfPresent(String.self, forKey: .outputContainer)
        videoCodec = try container.decodeIfPresent(String.self, forKey: .videoCodec)
        audioCodec = try container.decodeIfPresent(String.self, forKey: .audioCodec)
        outputFileBytes = try container.decodeIfPresent(Int64.self, forKey: .outputFileBytes)
        mayNotPlayInQuickTime = try container.decodeIfPresent(Bool.self, forKey: .mayNotPlayInQuickTime) ?? false
        warnings = try container.decodeIfPresent([String].self, forKey: .warnings) ?? []
        error = try container.decodeIfPresent(DownloadError.self, forKey: .error)
        pendingConfirmation = try container.decodeIfPresent(PendingConfirmation.self, forKey: .pendingConfirmation)
        previewConfirmed = try container.decodeIfPresent(Bool.self, forKey: .previewConfirmed) ?? false
        collection = try container.decodeIfPresent(CollectionPlan.self, forKey: .collection)
        childIDs = try container.decodeIfPresent([UUID].self, forKey: .childIDs) ?? []
        retryOf = try container.decodeIfPresent(UUID.self, forKey: .retryOf)
        automaticRetryCount = try container.decodeIfPresent(Int.self, forKey: .automaticRetryCount) ?? 0
        tempDirectoryName = try container.decodeIfPresent(String.self, forKey: .tempDirectoryName) ?? id.uuidString.lowercased()
    }
}

public struct QueueEnvelope: Codable, Sendable, Equatable {
    public var schemaVersion: Int
    public var jobs: [Job]
    public var activeJobID: UUID?
    /// Jobs that were running when the app stopped; shown as interrupted.
    public var interruptedJobIDs: [UUID]

    public init(
        schemaVersion: Int = 1,
        jobs: [Job] = [],
        activeJobID: UUID? = nil,
        interruptedJobIDs: [UUID] = []
    ) {
        self.schemaVersion = schemaVersion
        self.jobs = jobs
        self.activeJobID = activeJobID
        self.interruptedJobIDs = interruptedJobIDs
    }
}
