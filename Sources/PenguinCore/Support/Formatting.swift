import Foundation

/// Formatting helpers shared by the core and UI. Kept free of UI imports.
public enum ByteFormat {
    /// Locale-aware byte count, e.g. "1.4 MB". Uses decimal units because that
    /// is what most download sites report.
    public static func bytes(_ value: Int64?, style: ByteCountFormatter.CountStyle = .file) -> String? {
        guard let value, value >= 0 else { return nil }
        let formatter = ByteCountFormatter()
        formatter.countStyle = style
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        formatter.includesUnit = true
        formatter.isAdaptive = true
        return formatter.string(fromByteCount: value)
    }

    public static func speed(_ bytesPerSecond: Double?) -> String? {
        guard let bytesPerSecond, bytesPerSecond > 0 else { return nil }
        return bytes(Int64(bytesPerSecond)) .map { "\($0)/s" }
    }

    public static func duration(_ seconds: Double?) -> String? {
        guard let seconds, seconds.isFinite, seconds >= 0 else { return nil }
        let total = Int(seconds.rounded())
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }

    public static func eta(_ seconds: Int?) -> String? {
        guard let seconds, seconds >= 0 else { return nil }
        return duration(Double(seconds))
    }
}

/// The 255-byte filename budget. yt-dlp's `%(title).150B` truncates by bytes,
/// but Penguin also validates the final name so extension/collision suffixes
/// cannot push it over the filesystem limit.
public enum FilenameBudget {
    public static let maxBytes = 255

    public static func fits(_ name: String) -> Bool {
        name.utf8.count <= maxBytes
    }

    /// Truncates a stem so `stem + suffix` fits within the byte budget without
    /// splitting a grapheme cluster.
    public static func truncatedStem(_ stem: String, suffix: String) -> String {
        let budget = maxBytes - suffix.utf8.count
        guard budget > 0 else { return String(suffix.prefix(maxBytes)) }
        if stem.utf8.count <= budget { return stem + suffix }
        var result = ""
        for character in stem {
            let candidate = result + String(character)
            if candidate.utf8.count > budget { break }
            result = candidate
        }
        return result + suffix
    }
}
