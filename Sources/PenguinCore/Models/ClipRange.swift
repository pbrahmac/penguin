import Foundation

/// Parsing and display for clip timestamps. Input accepts `ss`, `mm:ss`, and
/// `hh:mm:ss`, each with an optional fractional second. Values are stored as
/// seconds so the range is a stable, comparable key for duplicate detection.
public enum ClipTime {
    /// Parses a user-entered timestamp. Returns `nil` for empty, negative,
    /// non-numeric, or out-of-range components.
    public static func parse(_ raw: String) -> Double? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }

        let components = text.split(separator: ":", omittingEmptySubsequences: false)
        guard (1...3).contains(components.count) else { return nil }

        var total = 0.0
        for (index, component) in components.enumerated() {
            let isLast = index == components.count - 1
            if isLast {
                guard isSecondsComponent(component), let value = Double(component) else { return nil }
                if components.count > 1, value >= 60 { return nil }
                total = total * 60 + value
            } else {
                guard isIntegerComponent(component), let value = Int(component) else { return nil }
                if index > 0, value >= 60 { return nil }
                total = total * 60 + Double(value)
            }
        }
        guard total.isFinite, total >= 0, total <= maximumSeconds else { return nil }
        return total
    }

    /// Keeps later millisecond conversions inside `Int`.
    private static let maximumSeconds = Double(Int.max / 1000)

    /// The canonical display form: `m:ss` below one hour, `h:mm:ss` at or above
    /// one hour, with `.mmm` only when the value has a fractional second.
    public static func format(_ seconds: Double, includeMilliseconds: Bool = true) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let totalMilliseconds = Int((min(seconds, maximumSeconds) * 1000).rounded())
        let milliseconds = totalMilliseconds % 1000
        let wholeSeconds = totalMilliseconds / 1000
        let hours = wholeSeconds / 3600
        let minutes = (wholeSeconds % 3600) / 60
        let secs = wholeSeconds % 60

        let base: String
        if hours > 0 {
            base = String(format: "%d:%02d:%02d", hours, minutes, secs)
        } else {
            base = String(format: "%d:%02d", minutes, secs)
        }
        if includeMilliseconds, milliseconds > 0 {
            return "\(base).\(String(format: "%03d", milliseconds))"
        }
        return base
    }

    /// The value yt-dlp receives in `--download-sections`. Always includes
    /// hours and milliseconds so the parser cannot interpret it as a chapter
    /// name or a bare seconds value.
    public static func ytDlpStamp(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00:00.000" }
        let totalMilliseconds = Int((min(seconds, maximumSeconds) * 1000).rounded())
        let milliseconds = totalMilliseconds % 1000
        let wholeSeconds = totalMilliseconds / 1000
        let hours = wholeSeconds / 3600
        let minutes = (wholeSeconds % 3600) / 60
        let secs = wholeSeconds % 60
        return String(format: "%d:%02d:%02d.%03d", hours, minutes, secs, milliseconds)
    }

    /// A filename-safe token such as `12m30s` or `1h02m03.250s`.
    public static func fileToken(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0s" }
        let totalMilliseconds = Int((min(seconds, maximumSeconds) * 1000).rounded())
        let milliseconds = totalMilliseconds % 1000
        let wholeSeconds = totalMilliseconds / 1000
        let hours = wholeSeconds / 3600
        let minutes = (wholeSeconds % 3600) / 60
        let secs = wholeSeconds % 60

        let base: String
        if hours > 0 {
            base = "\(hours)h\(String(format: "%02d", minutes))m\(String(format: "%02d", secs))"
        } else if minutes > 0 {
            base = "\(minutes)m\(String(format: "%02d", secs))"
        } else {
            base = "\(secs)"
        }
        if milliseconds > 0 {
            return "\(base).\(String(format: "%03d", milliseconds))s"
        }
        return "\(base)s"
    }

    private static func isIntegerComponent(_ component: Substring) -> Bool {
        !component.isEmpty && component.allSatisfy { $0.isASCII && $0.isWholeNumber }
    }

    private static func isSecondsComponent(_ component: Substring) -> Bool {
        let pieces = component.split(separator: ".", omittingEmptySubsequences: false)
        guard pieces.count == 1 || pieces.count == 2 else { return false }
        guard pieces.allSatisfy({ !$0.isEmpty && $0.allSatisfy { $0.isASCII && $0.isWholeNumber } }) else {
            return false
        }
        return true
    }
}

public enum ClipValidationError: Error, Sendable, Equatable {
    case invalidStart
    case invalidEnd
    case endBeforeStart
    case startPastDuration

    public var message: String {
        switch self {
        case .invalidStart: return "Enter a valid start time."
        case .invalidEnd: return "Enter a valid end time."
        case .endBeforeStart: return "The end must be after the start."
        case .startPastDuration: return "The start must be before the item ends."
        }
    }
}

/// A fixed download range. Equality is exact and intentionally part of the
/// duplicate key: a full download, and two different clips, are three outputs.
public struct ClipRange: Codable, Sendable, Equatable, Hashable {
    public var start: Double
    public var end: Double

    public init(start: Double, end: Double) {
        self.start = start
        self.end = end
    }

    public var duration: Double { max(0, end - start) }

    public var displayRange: String {
        "\(ClipTime.format(start))–\(ClipTime.format(end))"
    }

    public var displayLength: String {
        ClipTime.format(duration)
    }

    /// Included in the output filename, taking its room from the title budget.
    public var filenameSuffix: String {
        " [clip \(ClipTime.fileToken(start))-\(ClipTime.fileToken(end))]"
    }

    public var ytDlpSection: String {
        "*\(ClipTime.ytDlpStamp(start))-\(ClipTime.ytDlpStamp(end))"
    }

    /// Validates the range and clamps its end to a known duration.
    public func clamped(to duration: Double?) -> ClipRange? {
        guard start.isFinite, end.isFinite, start >= 0, end > start else { return nil }
        guard let duration else { return self }
        guard duration.isFinite, duration > 0 else { return nil }
        guard start < duration else { return nil }
        return ClipRange(start: start, end: min(end, duration))
    }

    /// The share of the full item this clip represents, for proportional size
    /// estimates. Nil when the full duration is unknown.
    public func fraction(of duration: Double?) -> Double? {
        guard let duration, duration.isFinite, duration > 0 else { return nil }
        return min(max(self.duration / duration, 0), 1)
    }

    /// Parses and validates the preview card's two fields. An end past the
    /// probed duration is clamped rather than rejected.
    public static func resolve(
        startText: String,
        endText: String,
        duration: Double?
    ) -> Result<ClipRange, ClipValidationError> {
        guard let start = ClipTime.parse(startText) else { return .failure(.invalidStart) }
        guard let end = ClipTime.parse(endText) else { return .failure(.invalidEnd) }
        guard end > start else { return .failure(.endBeforeStart) }

        let range = ClipRange(start: start, end: end)
        guard let clamped = range.clamped(to: duration) else {
            if let duration, duration > 0, start >= duration {
                return .failure(.startPastDuration)
            }
            return .failure(.endBeforeStart)
        }
        return .success(clamped)
    }
}
