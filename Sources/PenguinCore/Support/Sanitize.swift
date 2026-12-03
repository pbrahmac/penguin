import Foundation

/// Sanitization for text that comes from yt-dlp output or probe metadata.
/// Everything from these sources is untrusted: titles, uploader names, error
/// messages, and file paths can contain control or bidirectional characters.
public enum Sanitize {
    /// Characters that can reorder text or hide content.
    private static let bidiAndControl: CharacterSet = {
        var set = CharacterSet.controlCharacters
        set.insert(charactersIn: "\u{200B}\u{200C}\u{200D}\u{200E}\u{200F}"
            + "\u{202A}\u{202B}\u{202C}\u{202D}\u{202E}"
            + "\u{2066}\u{2067}\u{2068}\u{2069}"
            + "\u{FEFF}")
        return set
    }()

    /// Returns a display-safe string suitable for labels, tooltips, and logs.
    public static func displayText(_ raw: String, maxLength: Int = 500) -> String {
        let stripped = raw.unicodeScalars
            .filter { !bidiAndControl.contains($0) }
            .reduce(into: String.UnicodeScalarView()) { $0.append($1) }
        var result = String(stripped)
        // Normalize CRLF/CR and collapse other whitespace runs that could look
        // like layout instructions.
        result = result.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = result.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        result = lines.joined(separator: " ")
        if result.count > maxLength {
            result = String(result.prefix(maxLength)) + "…"
        }
        return result
    }

    /// For strings that must survive exactly (paths), strip only characters
    /// that cannot appear on a filesystem or would break a command argument.
    public static func safePath(_ raw: String) -> String? {
        guard !raw.contains("\0") else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return trimmed
    }

    /// Redacts a URL down to scheme + host for logs. Query strings and fragments
    /// may carry tokens and are always removed.
    public static func redactedURL(_ raw: String) -> String {
        guard let components = URLComponents(string: raw), let host = components.host else {
            return "<redacted-url>"
        }
        let scheme = components.scheme ?? "https"
        var result = "\(scheme)://\(host)"
        if let port = components.port {
            result += ":\(port)"
        }
        return result + "/…"
    }

    /// Removes query strings and fragments from a URL string while keeping it
    /// usable for duplicate detection where appropriate. For logs use
    /// `redactedURL` instead.
    public static func urlWithoutQuery(_ raw: String) -> String {
        guard var components = URLComponents(string: raw) else { return raw }
        components.query = nil
        components.fragment = nil
        return components.string ?? raw
    }

    /// A short, human description of the host for history and diagnostics.
    public static func host(_ raw: String) -> String {
        URLComponents(string: raw)?.host?.lowercased() ?? "unknown"
    }

    /// Redacts URLs inside a log line down to scheme+host, then strips control
    /// characters. Used for error details and diagnostics.
    public static func redactLogLine(_ raw: String) -> String {
        let cleaned = displayText(raw, maxLength: 1_000)
        guard let regex = try? NSRegularExpression(pattern: "https?://[^\\s\"'<>]+", options: [.caseInsensitive]) else {
            return cleaned
        }
        let range = NSRange(cleaned.startIndex..<cleaned.endIndex, in: cleaned)
        let matches = regex.matches(in: cleaned, options: [], range: range)
        var result = cleaned
        for match in matches.reversed() {
            guard let matchRange = Range(match.range, in: result) else { continue }
            let candidate = String(result[matchRange])
            result.replaceSubrange(matchRange, with: redactedURL(candidate))
        }
        return result
    }
}
