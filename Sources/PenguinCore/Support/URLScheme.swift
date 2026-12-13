import Foundation

/// A request received through the `penguin://` URL scheme. Parsing lives in
/// the core so the grammar is testable without AppKit; the app only decides
/// when to hand the request to `DownloadManager`.
public struct URLSchemeRequest: Sendable, Equatable {
    public var urlString: String
    public var mode: MediaMode?
    public var preset: VideoPreset?
    public var maxHeight: Int?
    public var audioFormat: AudioFormat?
    public var clip: ClipRange?
    /// The caller asked to skip the preview (`auto=1`). The app only honors
    /// this when the person enabled "allow auto-download" in Settings;
    /// `DownloadManager.enqueue` applies that gate, so parsing stays neutral.
    public var autoStart: Bool
    /// An explicit download folder (`destination=`), already tilde-expanded
    /// and standardized by the parser. Nil means the Settings destination.
    /// Unlike `autoStart`, this is part of the request's identity: the same
    /// link aimed at two folders is two different downloads.
    public var destinationFolder: String?

    public init(
        urlString: String,
        mode: MediaMode? = nil,
        preset: VideoPreset? = nil,
        maxHeight: Int? = nil,
        audioFormat: AudioFormat? = nil,
        clip: ClipRange? = nil,
        autoStart: Bool = false,
        destinationFolder: String? = nil
    ) {
        self.urlString = urlString
        self.mode = mode
        self.preset = preset
        self.maxHeight = maxHeight
        self.audioFormat = audioFormat
        self.clip = clip
        self.autoStart = autoStart
        self.destinationFolder = destinationFolder
    }

    /// Cap the raw invocation before parsing. Any local process can open the
    /// scheme, so an unbounded query string is not acceptable input.
    public static let maximumLength = 8 * 1024

    /// Heights the UI offers. A known parameter outside this set is rejected
    /// rather than silently rounded to a different quality.
    public static let allowedMaxHeights = [2160, 1440, 1080, 720, 480, 360]

    /// Longest accepted `destination` after expansion. The 8 KB link cap
    /// already bounds the raw query; this keeps a pathological path out of
    /// the persisted queue.
    public static let maximumDestinationLength = 1024

    /// Parses `penguin://download?url=…` plus optional options. Unknown
    /// parameters are ignored for forward compatibility; malformed known
    /// parameters fail with a message instead of falling back.
    public static func parse(_ raw: String) -> Result<URLSchemeRequest, URLSchemeFailure> {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.utf8.count <= maximumLength else { return .failure(.tooLong) }
        guard !trimmed.isEmpty else { return .failure(.malformed) }
        guard let components = URLComponents(string: trimmed),
              components.scheme?.lowercased() == "penguin" else {
            return .failure(.malformed)
        }

        let host = components.host?.lowercased() ?? ""
        let path = components.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
        let action = [host, path].filter { !$0.isEmpty }.joined(separator: "/")
        guard action == "download" else { return .failure(.unsupportedAction(action.isEmpty ? nil : action)) }

        var parameters: [String: String] = [:]
        let known: Set<String> = ["url", "mode", "preset", "maxheight", "audioformat", "start", "end", "auto", "destination"]
        for item in components.queryItems ?? [] {
            let name = item.name.lowercased()
            guard known.contains(name) else { continue }
            guard parameters[name] == nil else { return .failure(.duplicateParameter(name)) }
            parameters[name] = item.value ?? ""
        }

        guard let rawTarget = parameters["url"], !rawTarget.isEmpty else {
            return .failure(.missingURL)
        }
        let target: URLValidation.ValidatedURL
        switch URLValidation.validate(rawTarget) {
        case .success(let value):
            target = value
        case .failure(let failure):
            return .failure(.unsupportedTarget(failure))
        }

        var mode: MediaMode?
        if let rawMode = parameters["mode"] {
            guard let value = MediaMode(rawValue: rawMode.lowercased()) else {
                return .failure(.invalidValue(
                    parameter: "mode",
                    value: rawMode,
                    allowed: MediaMode.allCases.map(\.rawValue)
                ))
            }
            mode = value
        }

        var preset: VideoPreset?
        if let rawPreset = parameters["preset"] {
            guard let value = VideoPreset(rawValue: rawPreset.lowercased()) else {
                return .failure(.invalidValue(
                    parameter: "preset",
                    value: rawPreset,
                    allowed: VideoPreset.allCases.map(\.rawValue)
                ))
            }
            preset = value
        }

        var maxHeight: Int?
        if let rawHeight = parameters["maxheight"] {
            guard let value = Int(rawHeight), allowedMaxHeights.contains(value) else {
                return .failure(.invalidValue(
                    parameter: "maxHeight",
                    value: rawHeight,
                    allowed: allowedMaxHeights.map(String.init)
                ))
            }
            maxHeight = value
        }

        var audioFormat: AudioFormat?
        if let rawFormat = parameters["audioformat"] {
            guard let value = AudioFormat(rawValue: rawFormat.lowercased()) else {
                return .failure(.invalidValue(
                    parameter: "audioFormat",
                    value: rawFormat,
                    allowed: AudioFormat.allCases.map(\.rawValue)
                ))
            }
            audioFormat = value
        }

        let startText = parameters["start"]
        let endText = parameters["end"]
        var clip: ClipRange?
        switch (startText, endText) {
        case (nil, nil):
            break
        case let (startText?, endText?):
            guard let start = ClipTime.parse(startText) else { return .failure(.invalidStart) }
            guard let end = ClipTime.parse(endText) else { return .failure(.invalidEnd) }
            guard end > start else { return .failure(.endBeforeStart) }
            clip = ClipRange(start: start, end: end)
        default:
            return .failure(.incompleteClip)
        }

        // `destination` must name a folder: tilde-expand (`~/…` from scripts),
        // then standardize so `.`/`..` segments resolve visibly instead of
        // hiding where the file will land. The preview card shows this exact
        // path, which is what makes a non-auto link's consent meaningful.
        // Existence is not checked here — parsing must stay pure; the manager
        // rejects an existing file at enqueue and creates a missing folder
        // when the download starts.
        var destinationFolder: String?
        if let rawDestination = parameters["destination"] {
            let trimmed = rawDestination.trimmingCharacters(in: .whitespacesAndNewlines)
            let expanded = (trimmed as NSString).expandingTildeInPath
            // Standardize only absolute paths: `URL(fileURLWithPath:)` would
            // silently absolutize a relative one against the working
            // directory, hiding the relative-ness the guard below rejects.
            let standardized = expanded.hasPrefix("/")
                ? URL(fileURLWithPath: expanded).standardizedFileURL.path
                : expanded
            let hasControl = standardized.unicodeScalars.contains { scalar in
                scalar.value < 0x20 || scalar.value == 0x7F
            }
            guard !trimmed.isEmpty, !hasControl, standardized.hasPrefix("/"),
                  standardized.utf8.count <= maximumDestinationLength else {
                return .failure(.invalidValue(
                    parameter: "destination",
                    value: rawDestination,
                    allowed: ["an absolute path or ~/… under 1024 characters"]
                ))
            }
            destinationFolder = standardized
        }

        // `auto` is a flag: bare `&auto` (empty value) means on, like `=1`.
        // Anything else must spell out on/off; an unrecognized value fails
        // loudly instead of guessing whether the caller wanted a download.
        var autoStart = false
        if let rawAuto = parameters["auto"] {
            switch rawAuto.lowercased() {
            case "", "1", "true", "yes":
                autoStart = true
            case "0", "false", "no":
                autoStart = false
            default:
                return .failure(.invalidValue(
                    parameter: "auto",
                    value: rawAuto,
                    allowed: ["1", "true", "yes", "0", "false", "no"]
                ))
            }
        }

        return .success(URLSchemeRequest(
            urlString: target.url.absoluteString,
            mode: mode,
            preset: preset,
            maxHeight: maxHeight,
            audioFormat: audioFormat,
            clip: clip,
            autoStart: autoStart,
            destinationFolder: destinationFolder
        ))
    }

    /// A stable key for rapid-repeat suppression and already-queued checks.
    /// Missing options resolve exactly as `enqueue` would resolve them.
    /// `autoStart` is deliberately excluded: it changes how a job starts,
    /// not what it downloads, so an auto link matches the job a plain link
    /// already queued. `destinationFolder` is included (resolved against
    /// Settings when absent): aiming the same link at another folder is a
    /// different request, not a repeat.
    public func fingerprint(settings: Settings) -> String {
        let resolvedMode = mode ?? settings.mediaMode
        let resolvedPreset = preset ?? settings.videoPreset
        let resolvedHeight = resolvedMode == .video ? (maxHeight ?? settings.maxHeight) : nil
        let resolvedAudio = audioFormat ?? settings.audioFormat
        let resolvedDestination = destinationFolder ?? settings.destinationFolder
        return URLSchemeRequest.fingerprint(
            urlString: urlString,
            mode: resolvedMode,
            preset: resolvedPreset,
            maxHeight: resolvedHeight,
            audioFormat: resolvedAudio,
            clip: clip,
            destinationFolder: resolvedDestination
        )
    }

    /// True when `job` is the same request this link describes. A job that
    /// already finished does not count: asking again is a new download.
    public func matches(job: Job, settings: Settings) -> Bool {
        guard !job.state.isTerminal, job.parentID == nil else { return false }
        return URLSchemeRequest.fingerprint(
            urlString: job.urlString,
            mode: job.mode,
            preset: job.preset,
            maxHeight: job.maxHeight,
            audioFormat: job.audioFormat,
            clip: job.clip,
            destinationFolder: job.destinationFolder ?? settings.destinationFolder
        ) == fingerprint(settings: settings)
    }

    public static func fingerprint(
        urlString: String,
        mode: MediaMode,
        preset: VideoPreset,
        maxHeight: Int?,
        audioFormat: AudioFormat,
        clip: ClipRange?,
        destinationFolder: String? = nil
    ) -> String {
        let height = maxHeight.map(String.init) ?? "none"
        let range = clip.map { "\($0.start)-\($0.end)" } ?? "full"
        return [urlString, mode.rawValue, preset.rawValue, height, audioFormat.rawValue, range, destinationFolder ?? ""]
            .joined(separator: "|")
    }
}

public enum URLSchemeFailure: Error, Sendable, Equatable {
    case tooLong
    case malformed
    case unsupportedAction(String?)
    case missingURL
    case unsupportedTarget(URLValidation.Failure)
    case invalidValue(parameter: String, value: String, allowed: [String])
    case duplicateParameter(String)
    case incompleteClip
    case invalidStart
    case invalidEnd
    case endBeforeStart

    public var message: String {
        switch self {
        case .tooLong:
            return String(localized: "That penguin:// link is too long. Keep it under 8 KB.")
        case .malformed:
            return String(localized: "That penguin:// link couldn’t be read.")
        case .unsupportedAction(let action):
            if let action {
                return String(localized: "Penguin doesn’t recognize “\(action)” in a penguin:// link. Use penguin://download.")
            }
            return String(localized: "Use penguin://download to send a link to Penguin.")
        case .missingURL:
            return String(localized: "The penguin:// link needs a url parameter.")
        case .unsupportedTarget(let failure):
            return failure.message
        case .invalidValue(let parameter, let value, let allowed):
            return String(localized: "“\(value)” isn’t a valid \(parameter). Use \(allowed.joined(separator: ", ")).")
        case .duplicateParameter(let name):
            return String(localized: "The penguin:// link repeats the \(name) parameter.")
        case .incompleteClip:
            return String(localized: "Set both start and end for a clip.")
        case .invalidStart:
            return String(localized: "Enter a valid clip start time.")
        case .invalidEnd:
            return String(localized: "Enter a valid clip end time.")
        case .endBeforeStart:
            return String(localized: "The clip end must be after its start.")
        }
    }
}
