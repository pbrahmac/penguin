import Foundation

public struct Settings: Codable, Sendable, Equatable {
    public static let currentSchemaVersion = 1

    public var destinationFolder: String
    public var mediaMode: MediaMode
    public var videoPreset: VideoPreset
    /// Maximum height in pixels. `nil` means no cap (only meaningful for Best).
    public var maxHeight: Int?
    public var audioFormat: AudioFormat
    public var cookieMode: CookieMode
    public var manualCookieFile: String?
    public var browserCookies: BrowserCookieSelection
    public var yabSpaceID: String?
    public var clipboardSuggestion: Bool
    /// Honors the `auto=1` parameter on `penguin://` links, letting them skip
    /// the preview and start downloading. Off by default: any local app can
    /// open the scheme, so the preview stays the consent gate until the
    /// person opts in here.
    public var allowURLSchemeAutoDownload: Bool
    public var notificationsEnabled: Bool
    public var notifyForUpdates: Bool
    public var launchAtLogin: Bool
    public var automaticUpdateChecks: Bool
    /// Download and install updates without a prompt. Off by default; a
    /// download in progress still postpones the install.
    public var automaticallyInstallUpdates: Bool
    public var proxyMode: ProxyMode
    public var manualProxy: String?
    public var rateLimit: String?
    public var toolOverrides: ToolOverrides

    public init(
        destinationFolder: String = Settings.defaultDestination,
        mediaMode: MediaMode = .video,
        videoPreset: VideoPreset = .compatible,
        maxHeight: Int? = 1080,
        audioFormat: AudioFormat = .m4a,
        cookieMode: CookieMode = .none,
        manualCookieFile: String? = nil,
        browserCookies: BrowserCookieSelection = BrowserCookieSelection(),
        yabSpaceID: String? = nil,
        clipboardSuggestion: Bool = true,
        allowURLSchemeAutoDownload: Bool = false,
        notificationsEnabled: Bool = false,
        notifyForUpdates: Bool = true,
        launchAtLogin: Bool = false,
        automaticUpdateChecks: Bool = true,
        automaticallyInstallUpdates: Bool = false,
        proxyMode: ProxyMode = .automatic,
        manualProxy: String? = nil,
        rateLimit: String? = nil,
        toolOverrides: ToolOverrides = ToolOverrides()
    ) {
        self.destinationFolder = destinationFolder
        self.mediaMode = mediaMode
        self.videoPreset = videoPreset
        self.maxHeight = maxHeight
        self.audioFormat = audioFormat
        self.cookieMode = cookieMode
        self.manualCookieFile = manualCookieFile
        self.browserCookies = browserCookies
        self.yabSpaceID = yabSpaceID
        self.clipboardSuggestion = clipboardSuggestion
        self.allowURLSchemeAutoDownload = allowURLSchemeAutoDownload
        self.notificationsEnabled = notificationsEnabled
        self.notifyForUpdates = notifyForUpdates
        self.launchAtLogin = launchAtLogin
        self.automaticUpdateChecks = automaticUpdateChecks
        self.automaticallyInstallUpdates = automaticallyInstallUpdates
        self.proxyMode = proxyMode
        self.manualProxy = manualProxy
        self.rateLimit = rateLimit
        self.toolOverrides = toolOverrides
    }

    public static var defaultDestination: String {
        FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first?.path
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads").path
    }

    public var destinationURL: URL {
        URL(fileURLWithPath: destinationFolder, isDirectory: true)
    }

    public var effectiveMaxHeight: Int? {
        mediaMode == .video ? maxHeight : nil
    }

    private enum CodingKeys: String, CodingKey {
        case destinationFolder, mediaMode, videoPreset, maxHeight, audioFormat, cookieMode
        case manualCookieFile, browserCookies, yabSpaceID, clipboardSuggestion, allowURLSchemeAutoDownload, notificationsEnabled
        case notifyForUpdates, launchAtLogin, automaticUpdateChecks, automaticallyInstallUpdates, proxyMode, manualProxy, rateLimit, toolOverrides
    }

    public init(from decoder: any Decoder) throws {
        let defaults = Settings()
        let container = try decoder.container(keyedBy: CodingKeys.self)
        destinationFolder = try container.decodeIfPresent(String.self, forKey: .destinationFolder) ?? defaults.destinationFolder
        mediaMode = try container.decodeIfPresent(MediaMode.self, forKey: .mediaMode) ?? defaults.mediaMode
        videoPreset = try container.decodeIfPresent(VideoPreset.self, forKey: .videoPreset) ?? defaults.videoPreset
        maxHeight = try container.decodeIfPresent(Int.self, forKey: .maxHeight)
        audioFormat = try container.decodeIfPresent(AudioFormat.self, forKey: .audioFormat) ?? defaults.audioFormat
        cookieMode = try container.decodeIfPresent(CookieMode.self, forKey: .cookieMode) ?? defaults.cookieMode
        manualCookieFile = try container.decodeIfPresent(String.self, forKey: .manualCookieFile)
        browserCookies = try container.decodeIfPresent(BrowserCookieSelection.self, forKey: .browserCookies) ?? defaults.browserCookies
        yabSpaceID = try container.decodeIfPresent(String.self, forKey: .yabSpaceID)
        clipboardSuggestion = try container.decodeIfPresent(Bool.self, forKey: .clipboardSuggestion) ?? defaults.clipboardSuggestion
        allowURLSchemeAutoDownload = try container.decodeIfPresent(Bool.self, forKey: .allowURLSchemeAutoDownload) ?? defaults.allowURLSchemeAutoDownload
        notificationsEnabled = try container.decodeIfPresent(Bool.self, forKey: .notificationsEnabled) ?? defaults.notificationsEnabled
        notifyForUpdates = try container.decodeIfPresent(Bool.self, forKey: .notifyForUpdates) ?? defaults.notifyForUpdates
        launchAtLogin = try container.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? defaults.launchAtLogin
        automaticUpdateChecks = try container.decodeIfPresent(Bool.self, forKey: .automaticUpdateChecks) ?? defaults.automaticUpdateChecks
        automaticallyInstallUpdates = try container.decodeIfPresent(Bool.self, forKey: .automaticallyInstallUpdates) ?? defaults.automaticallyInstallUpdates
        proxyMode = try container.decodeIfPresent(ProxyMode.self, forKey: .proxyMode) ?? defaults.proxyMode
        manualProxy = try container.decodeIfPresent(String.self, forKey: .manualProxy)
        rateLimit = try container.decodeIfPresent(String.self, forKey: .rateLimit)
        toolOverrides = try container.decodeIfPresent(ToolOverrides.self, forKey: .toolOverrides) ?? defaults.toolOverrides
    }
}

public struct SettingsEnvelope: Codable, Sendable, Equatable {
    public var schemaVersion: Int
    public var settings: Settings

    public init(schemaVersion: Int = Settings.currentSchemaVersion, settings: Settings) {
        self.schemaVersion = schemaVersion
        self.settings = settings
    }
}
