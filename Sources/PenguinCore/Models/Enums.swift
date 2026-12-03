import Foundation

public enum MediaMode: String, Codable, Sendable, CaseIterable, Identifiable {
    case video
    case audio

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .video: return "Video"
        case .audio: return "Audio"
        }
    }
}

public enum VideoPreset: String, Codable, Sendable, CaseIterable, Identifiable {
    /// H.264 + AAC in MP4 where possible; default 1080p maximum.
    case compatible
    /// Highest quality the source offers. May be VP9/AV1/Opus in MKV/WebM.
    case best

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .compatible: return "Compatible (Mac)"
        case .best: return "Best available"
        }
    }

    public var explanation: String {
        switch self {
        case .compatible:
            return "H.264 video and AAC audio in an MP4 that plays in QuickTime, Photos, and on other Apple devices. Many sites cap H.264 at 1080p."
        case .best:
            return "The highest quality the site offers. May produce VP9/AV1 video or Opus audio that QuickTime cannot play."
        }
    }
}

public enum AudioFormat: String, Codable, Sendable, CaseIterable, Identifiable {
    case m4a
    case mp3
    case opus
    case flac
    case original

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .m4a: return "M4A"
        case .mp3: return "MP3"
        case .opus: return "Opus"
        case .flac: return "FLAC"
        case .original: return "Original audio"
        }
    }

    public var explanation: String {
        switch self {
        case .m4a: return "AAC in M4A. No re-encode when the source is already AAC."
        case .mp3: return "Widely compatible, but always re-encoded."
        case .opus: return "Small and high quality, but not supported by all apps."
        case .flac: return "Lossless container. Cannot restore quality the source never had."
        case .original: return "Keep the source audio codec without conversion."
        }
    }

    /// Value passed to `--audio-format`. `best` means no conversion.
    public var ytDlpValue: String {
        switch self {
        case .m4a: return "m4a"
        case .mp3: return "mp3"
        case .opus: return "opus"
        case .flac: return "flac"
        case .original: return "best"
        }
    }
}

public enum CookieMode: String, Codable, Sendable, CaseIterable, Identifiable {
    case none
    case manualFile
    case browser
    case yab

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .none: return "None"
        case .manualFile: return "Cookie file"
        case .browser: return "Browser"
        case .yab: return "Yab"
        }
    }

    public var explanation: String {
        switch self {
        case .none: return "Download without cookies. Works for public media."
        case .manualFile: return "Use a Netscape-format cookies file. Penguin works from a temporary copy and never modifies your file."
        case .browser: return "Let yt-dlp read cookies from an installed browser. macOS may ask for your login password."
        case .yab: return "Read cookies from Yab's Chromium tabs. WebKit-tab sign-ins are not visible."
        }
    }
}

public enum SupportedBrowser: String, Codable, Sendable, CaseIterable, Identifiable {
    case chrome
    case safari
    case firefox
    case edge
    case brave
    case chromium
    case opera
    case vivaldi
    case whale

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .chrome: return "Google Chrome"
        case .safari: return "Safari"
        case .firefox: return "Firefox"
        case .edge: return "Microsoft Edge"
        case .brave: return "Brave"
        case .chromium: return "Chromium"
        case .opera: return "Opera"
        case .vivaldi: return "Vivaldi"
        case .whale: return "Whale"
        }
    }
}

public struct BrowserCookieSelection: Codable, Sendable, Equatable, Hashable {
    public var browser: SupportedBrowser
    public var profile: String?

    public init(browser: SupportedBrowser = .chrome, profile: String? = nil) {
        self.browser = browser
        self.profile = profile
    }
}

public enum ProxyMode: String, Codable, Sendable, CaseIterable, Identifiable {
    case automatic
    case manual
    case none

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .automatic: return "Automatic (system)"
        case .manual: return "Manual"
        case .none: return "None"
        }
    }
}

public struct ToolOverrides: Codable, Sendable, Equatable {
    public var ytDlp: String?
    public var ffmpeg: String?
    public var ffprobe: String?
    public var jsRuntime: String?

    public init(ytDlp: String? = nil, ffmpeg: String? = nil, ffprobe: String? = nil, jsRuntime: String? = nil) {
        self.ytDlp = ytDlp
        self.ffmpeg = ffmpeg
        self.ffprobe = ffprobe
        self.jsRuntime = jsRuntime
    }
}

public enum CollectionLimit: String, Codable, Sendable, CaseIterable, Identifiable {
    case five = "5"
    case ten = "10"
    case twentyFive = "25"
    case fifty = "50"
    case oneHundred = "100"

    public var id: String { rawValue }
    public var count: Int { Int(rawValue) ?? 10 }
    public var title: String { "\(rawValue) items" }
}
