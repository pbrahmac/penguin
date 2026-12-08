import Foundation

public struct MediaFormat: Codable, Sendable, Equatable, Identifiable {
    public var formatID: String
    public var ext: String
    public var width: Int?
    public var height: Int?
    public var vcodec: String?
    public var acodec: String?
    public var filesize: Int64?
    public var filesizeApprox: Int64?
    public var tbr: Double?
    public var protocolName: String?
    public var formatNote: String?

    public init(
        formatID: String,
        ext: String,
        width: Int? = nil,
        height: Int? = nil,
        vcodec: String? = nil,
        acodec: String? = nil,
        filesize: Int64? = nil,
        filesizeApprox: Int64? = nil,
        tbr: Double? = nil,
        protocolName: String? = nil,
        formatNote: String? = nil
    ) {
        self.formatID = formatID
        self.ext = ext
        self.width = width
        self.height = height
        self.vcodec = vcodec
        self.acodec = acodec
        self.filesize = filesize
        self.filesizeApprox = filesizeApprox
        self.tbr = tbr
        self.protocolName = protocolName
        self.formatNote = formatNote
    }

    public var id: String { formatID }

    public var hasVideo: Bool {
        guard let vcodec else { return false }
        return vcodec != "none" && !vcodec.isEmpty
    }

    public var hasAudio: Bool {
        guard let acodec else { return false }
        return acodec != "none" && !acodec.isEmpty
    }

    public var isCombined: Bool { hasVideo && hasAudio }

    public var isH264: Bool {
        vcodec?.lowercased().hasPrefix("avc") == true
    }

    public var isAAC: Bool {
        let codec = acodec?.lowercased() ?? ""
        return codec.hasPrefix("mp4a") || codec == "aac"
    }

    public var sizeEstimate: Int64? { filesize ?? filesizeApprox }
}

public struct ProbeEntry: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var urlString: String?
    public var title: String?
    public var duration: Double?
    public var thumbnailURLString: String?

    public init(id: String, urlString: String? = nil, title: String? = nil, duration: Double? = nil, thumbnailURLString: String? = nil) {
        self.id = id
        self.urlString = urlString
        self.title = title
        self.duration = duration
        self.thumbnailURLString = thumbnailURLString
    }
}

public enum LiveState: String, Codable, Sendable {
    case notLive
    case live
    case upcoming
    case postLive
    case wasLive
    case unknown

    public var blocksDownload: Bool {
        switch self {
        case .live, .upcoming, .postLive:
            return true
        case .notLive, .wasLive, .unknown:
            return false
        }
    }
}

public struct ProbeResult: Codable, Sendable, Equatable {
    public var title: String
    public var mediaID: String
    public var extractor: String?
    public var uploader: String?
    public var webpageURLString: String
    public var duration: Double?
    public var thumbnailURLString: String?
    public var liveState: LiveState
    public var availability: String?
    public var ageLimit: Int?
    public var formats: [MediaFormat]
    public var isCollection: Bool
    public var entryCount: Int?
    public var entriesTruncated: Bool
    public var entries: [ProbeEntry]
    public var playlistID: String?
    public var playlistCount: Int?
    /// Whether this URL is a video that also belongs to a playlist ("watch URL
    /// with list"). Detected from metadata (`playlist_id`), never URL guessing.
    public var hasPlaylistContainer: Bool
    public var scheduledStartTime: Date?

    public init(
        title: String,
        mediaID: String,
        extractor: String? = nil,
        uploader: String? = nil,
        webpageURLString: String,
        duration: Double? = nil,
        thumbnailURLString: String? = nil,
        liveState: LiveState = .notLive,
        availability: String? = nil,
        ageLimit: Int? = nil,
        formats: [MediaFormat] = [],
        isCollection: Bool = false,
        entryCount: Int? = nil,
        entriesTruncated: Bool = false,
        entries: [ProbeEntry] = [],
        playlistID: String? = nil,
        playlistCount: Int? = nil,
        hasPlaylistContainer: Bool = false,
        scheduledStartTime: Date? = nil
    ) {
        self.title = title
        self.mediaID = mediaID
        self.extractor = extractor
        self.uploader = uploader
        self.webpageURLString = webpageURLString
        self.duration = duration
        self.thumbnailURLString = thumbnailURLString
        self.liveState = liveState
        self.availability = availability
        self.ageLimit = ageLimit
        self.formats = formats
        self.isCollection = isCollection
        self.entryCount = entryCount
        self.entriesTruncated = entriesTruncated
        self.entries = entries
        self.playlistID = playlistID
        self.playlistCount = playlistCount
        self.hasPlaylistContainer = hasPlaylistContainer
        self.scheduledStartTime = scheduledStartTime
    }

    /// Heights actually present on this item, descending.
    public var availableHeights: [Int] {
        Array(Set(formats.compactMap { $0.height }.filter { $0 > 0 })).sorted(by: >)
    }

    /// A rough estimate for the selected options, summed across the streams
    /// yt-dlp is likely to pick. Used for disk-space preflight only. A clip is
    /// scaled proportionally and is always approximate because cutting can
    /// change the encoded size.
    public func estimatedBytes(
        mode: MediaMode,
        preset: VideoPreset,
        maxHeight: Int?,
        audioFormat: AudioFormat,
        clip: ClipRange? = nil
    ) -> Int64? {
        let fullEstimate: Int64?
        if mode == .audio {
            let audio = formats.filter { $0.hasAudio && !$0.hasVideo }
            let fallback = formats.filter { $0.hasAudio }
            fullEstimate = (audio.isEmpty ? fallback : audio).compactMap(\.sizeEstimate).max()
        } else {
            let videos = formats.filter { $0.hasVideo && $0.height != nil }
            let candidates = videos.filter { maxHeight == nil || ($0.height ?? 0) <= (maxHeight ?? Int.max) }
            let pool = candidates.isEmpty ? videos : candidates
            if let best = pool.max(by: { ($0.height ?? 0) < ($1.height ?? 0) }) {
                var total = best.sizeEstimate ?? 0
                if !best.hasAudio, let audio = formats.filter({ $0.hasAudio && !$0.hasVideo }).compactMap(\.sizeEstimate).min() {
                    total += audio
                }
                fullEstimate = total > 0 ? total : nil
            } else {
                fullEstimate = formats.compactMap(\.sizeEstimate).max()
            }
        }

        guard let fullEstimate, let clip, let fraction = clip.fraction(of: duration) else {
            return fullEstimate
        }
        return Int64((Double(fullEstimate) * fraction).rounded())
    }
}
