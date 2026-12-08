import Foundation

public enum DownloadErrorKind: String, Codable, Sendable, CaseIterable {
    case invalidURL
    case missingDependency
    case incompatibleDependency
    case probeFailure
    case probeTimeout
    case liveStream
    case upcoming
    case postLive
    case noMatchingFormat
    case invalidClip
    case extractorBroken
    case botCheck
    case httpForbidden
    case rateLimited
    case network
    case dns
    case proxy
    case tls
    case cookieExtraction
    case authentication
    case ageRestricted
    case membersOnly
    case privateVideo
    case unavailable
    case geoRestricted
    case premiumOnly
    case diskFull
    case destinationUnavailable
    case permissionDenied
    case filenameTooLong
    case ffmpegFailure
    case cancelled
    case interrupted
    case unknown
}

public enum ErrorAction: String, Codable, Sendable {
    case checkForUpdates
    case waitAndRetry
    case useCookies
    case openSettings
    case checkNetwork
    case chooseAnotherQuality
    case freeDiskSpace
    case chooseDestination
    case signIn
    case retry
    case moveToApplications

    public var title: String {
        switch self {
        case .checkForUpdates: return "Check for Updates"
        case .waitAndRetry: return "Try Again Later"
        case .useCookies: return "Cookie Settings…"
        case .openSettings: return "Open Settings…"
        case .checkNetwork: return "Check Network"
        case .chooseAnotherQuality: return "Choose Another Quality"
        case .freeDiskSpace: return "Free Up Space"
        case .chooseDestination: return "Choose Destination…"
        case .signIn: return "Open in Browser"
        case .retry: return "Retry"
        case .moveToApplications: return "Move to Applications"
        }
    }
}

public struct DownloadError: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public var kind: DownloadErrorKind
    public var message: String
    public var technicalDetail: String?
    public var isRetryable: Bool
    public var action: ErrorAction?
    public var timestamp: Date

    public init(
        id: UUID = UUID(),
        kind: DownloadErrorKind,
        message: String,
        technicalDetail: String? = nil,
        isRetryable: Bool = false,
        action: ErrorAction? = nil,
        timestamp: Date = Date()
    ) {
        self.id = id
        self.kind = kind
        self.message = message
        self.technicalDetail = technicalDetail.map { Sanitize.displayText($0, maxLength: 2_000) }
        self.isRetryable = isRetryable
        self.action = action
        self.timestamp = timestamp
    }

    private enum CodingKeys: String, CodingKey {
        case id, kind, message, technicalDetail, isRetryable, action, timestamp
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        kind = try container.decodeIfPresent(DownloadErrorKind.self, forKey: .kind) ?? .unknown
        message = try container.decodeIfPresent(String.self, forKey: .message) ?? "The download failed."
        technicalDetail = try container.decodeIfPresent(String.self, forKey: .technicalDetail)
        isRetryable = try container.decodeIfPresent(Bool.self, forKey: .isRetryable) ?? false
        action = try container.decodeIfPresent(ErrorAction.self, forKey: .action)
        timestamp = try container.decodeIfPresent(Date.self, forKey: .timestamp) ?? Date()
    }

    /// A named constructor for the cases the UI and classifier need most.
    public static func make(_ kind: DownloadErrorKind, detail: String? = nil, message: String? = nil) -> DownloadError {
        let descriptor = kind.descriptor
        return DownloadError(
            kind: kind,
            message: message ?? descriptor.message,
            technicalDetail: detail,
            isRetryable: descriptor.isRetryable,
            action: descriptor.action
        )
    }
}

extension DownloadErrorKind {
    struct Descriptor {
        var message: String
        var isRetryable: Bool
        var action: ErrorAction?
    }

    var descriptor: Descriptor {
        switch self {
        case .invalidURL:
            return .init(message: "That link isn’t supported. Paste an http:// or https:// link.", isRetryable: false, action: nil)
        case .missingDependency:
            return .init(message: "Penguin is missing a tool it needs. Open Settings to repair the tool paths.", isRetryable: false, action: .openSettings)
        case .incompatibleDependency:
            return .init(message: "A selected tool is not a compatible Apple Silicon build. Open Settings to choose another.", isRetryable: false, action: .openSettings)
        case .probeFailure:
            return .init(message: "Penguin couldn’t read this link. The site may have changed or the link may be unavailable.", isRetryable: true, action: .checkForUpdates)
        case .probeTimeout:
            return .init(message: "Checking this link took too long. Try again, or use a link to a single video.", isRetryable: true, action: .retry)
        case .liveStream:
            return .init(message: "Live streams can’t be downloaded until they’ve finished.", isRetryable: false, action: nil)
        case .upcoming:
            return .init(message: "This video hasn’t started yet. Try again after it premieres.", isRetryable: true, action: .retry)
        case .postLive:
            return .init(message: "This stream has ended but is still being processed. Try again a little later.", isRetryable: true, action: .retry)
        case .noMatchingFormat:
            return .init(message: "No format matches the quality you chose. Try Best available or a lower maximum height.", isRetryable: false, action: .chooseAnotherQuality)
        case .invalidClip:
            return .init(message: "The clip range doesn’t fit this video. Choose a start before the end and an end within the video.", isRetryable: false, action: nil)
        case .extractorBroken:
            return .init(message: "This site changed and yt-dlp needs an update. Check for a newer Penguin release.", isRetryable: false, action: .checkForUpdates)
        case .botCheck:
            return .init(message: "The site asked to verify you’re not a bot. This has no guaranteed fix; try updating Penguin, waiting, or using cookies.", isRetryable: true, action: .useCookies)
        case .httpForbidden:
            return .init(message: "The site refused the download (403). Cookies may help if you’re signed in and authorized.", isRetryable: false, action: .useCookies)
        case .rateLimited:
            return .init(message: "The site is rate-limiting requests (429). Wait a while before trying again.", isRetryable: true, action: .waitAndRetry)
        case .network:
            return .init(message: "The network connection was interrupted. Check your connection and try again.", isRetryable: true, action: .retry)
        case .dns:
            return .init(message: "The website’s address couldn’t be found. Check your connection or DNS settings.", isRetryable: true, action: .checkNetwork)
        case .proxy:
            return .init(message: "The configured proxy refused or failed the connection. Check the proxy setting.", isRetryable: true, action: .openSettings)
        case .tls:
            return .init(message: "The secure connection failed. A corporate certificate or proxy may be intercepting it.", isRetryable: true, action: .checkNetwork)
        case .cookieExtraction:
            return .init(message: "Penguin couldn’t read cookies from the selected source. Check the cookie settings and try again.", isRetryable: true, action: .useCookies)
        case .authentication:
            return .init(message: "The site says you’re not signed in or not authorized. Sign in with a supported browser, then try again.", isRetryable: false, action: .signIn)
        case .ageRestricted:
            return .init(message: "This media is age-restricted. Signing in with cookies may let you download it if you’re authorized.", isRetryable: false, action: .useCookies)
        case .membersOnly:
            return .init(message: "This media is for members only. Use cookies from a signed-in browser session you’re entitled to use.", isRetryable: false, action: .useCookies)
        case .privateVideo:
            return .init(message: "This video is private. Penguin can’t download it.", isRetryable: false, action: nil)
        case .unavailable:
            return .init(message: "This media is unavailable, removed, or blocked.", isRetryable: false, action: nil)
        case .geoRestricted:
            return .init(message: "This media isn’t available in your region.", isRetryable: false, action: nil)
        case .premiumOnly:
            return .init(message: "This media requires a paid subscription.", isRetryable: false, action: nil)
        case .diskFull:
            return .init(message: "There isn’t enough free disk space. Free up space or choose another destination.", isRetryable: true, action: .freeDiskSpace)
        case .destinationUnavailable:
            return .init(message: "The destination folder is unavailable. Reconnect the volume or choose another folder.", isRetryable: true, action: .chooseDestination)
        case .permissionDenied:
            return .init(message: "Penguin doesn’t have permission to write there. Choose a different destination or grant access in System Settings.", isRetryable: false, action: .chooseDestination)
        case .filenameTooLong:
            return .init(message: "The resulting filename is too long for this folder. Choose a shorter title or another destination.", isRetryable: false, action: .chooseDestination)
        case .ffmpegFailure:
            return .init(message: "Merging or converting the file failed. The download may still be available in a different quality or format.", isRetryable: false, action: .chooseAnotherQuality)
        case .cancelled:
            return .init(message: "Download cancelled.", isRetryable: false, action: nil)
        case .interrupted:
            return .init(message: "The download was interrupted (the app quit or the Mac slept). Retry to resume where it stopped.", isRetryable: true, action: .retry)
        case .unknown:
            return .init(message: "The download failed for an unknown reason. The technical details may help with troubleshooting.", isRetryable: true, action: .retry)
        }
    }
}
