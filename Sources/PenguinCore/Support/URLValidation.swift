import Foundation

/// Input validation for the single entry point Penguin supports: a URL pasted
/// or typed into the field. This is deliberately conservative and never infers
/// anything about the media behind the URL.
public enum URLValidation {
    public struct ValidatedURL: Sendable, Equatable {
        public let url: URL
        /// Host including any IPv6 brackets removed by `URL.host`.
        public let host: String
    }

    public enum Failure: Error, Sendable, Equatable {
        case empty
        case leadingDash
        case unsupportedScheme(String?)
        case missingHost
        case malformed

        public var message: String {
            switch self {
            case .empty:
                return String(localized: "Enter a link to download.")
            case .leadingDash:
                return String(localized: "That doesn't look like a link. Paste an http or https URL.")
            case .unsupportedScheme(let scheme):
                if let scheme {
                    return String(localized: "Links must start with http:// or https://. “\(scheme)” isn’t supported.")
                }
                return String(localized: "Links must start with http:// or https://.")
            case .missingHost:
                return String(localized: "That link is missing a website address.")
            case .malformed:
                return String(localized: "That link could not be read. Check it and try again.")
            }
        }
    }

    /// Trims whitespace and validates an http/https URL with a host.
    public static func validate(_ raw: String) -> Result<ValidatedURL, Failure> {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .failure(.empty) }
        // Anything beginning with "-" could be parsed as an option by a child
        // process if it ever reached an argument list without `--`.
        guard !trimmed.hasPrefix("-") else { return .failure(.leadingDash) }
        guard let parsed = URLComponents(string: trimmed) else { return .failure(.malformed) }
        guard let scheme = parsed.scheme?.lowercased() else { return .failure(.unsupportedScheme(nil)) }
        guard scheme == "http" || scheme == "https" else { return .failure(.unsupportedScheme(scheme)) }
        guard let host = parsed.host, !host.isEmpty else { return .failure(.missingHost) }
        guard let url = parsed.url else { return .failure(.malformed) }
        // Reject whitespace inside the URL. URLComponents is lenient in places
        // where a pasted sentence should not become a URL.
        if trimmed.unicodeScalars.contains(where: { CharacterSet.whitespacesAndNewlines.contains($0) }) {
            return .failure(.malformed)
        }
        return .success(ValidatedURL(url: url, host: host.lowercased()))
    }

    public static func isValid(_ raw: String) -> Bool {
        if case .success = validate(raw) { return true }
        return false
    }

    /// Validates and returns a normalized absolute URL string for storage.
    public static func normalize(_ raw: String) -> Result<String, Failure> {
        switch validate(raw) {
        case .success(let value):
            return .success(value.url.absoluteString)
        case .failure(let failure):
            return .failure(failure)
        }
    }

    /// Host used for least-privilege cookie filtering.
    public static func host(of url: URL) -> String? {
        url.host?.lowercased()
    }
}
