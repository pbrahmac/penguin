import Foundation

/// Compares release tags such as `v0.1.10` with the app's own
/// `CFBundleShortVersionString` (`0.1.9`). Numeric components are compared as
/// integers, so `0.1.10` is newer than `0.1.9` rather than sorting as text.
public enum ReleaseVersion {
    /// The display form of a tag, without a leading `v`.
    public static func display(_ raw: String) -> String {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.first == "v" || value.first == "V" {
            value.removeFirst()
        }
        return value
    }

    /// True when `candidate` is a later version than `current`.
    public static func isNewer(_ candidate: String, than current: String) -> Bool {
        compare(candidate, current) == .orderedDescending
    }

    public static func compare(_ lhs: String, _ rhs: String) -> ComparisonResult {
        let left = components(lhs)
        let right = components(rhs)
        let count = max(left.count, right.count)
        for index in 0..<count {
            let a = index < left.count ? left[index] : 0
            let b = index < right.count ? right[index] : 0
            if a != b {
                return a > b ? .orderedDescending : .orderedAscending
            }
        }
        return .orderedSame
    }

    /// Pulls the leading integer out of each dotted component, ignoring a
    /// suffix such as `-beta.2` or a build number.
    private static func components(_ raw: String) -> [Int] {
        let value = display(raw)
        // A suffix such as `-beta.1` or `+build.7` is not part of the version
        // ordering; strip it before splitting so it cannot add components.
        let core = value.split(whereSeparator: { $0 == "-" || $0 == "+" }).first ?? ""
        var result: [Int] = []
        for part in core.split(separator: ".", omittingEmptySubsequences: false) {
            let digits = part.prefix(while: { $0.isNumber })
            result.append(Int(digits) ?? 0)
        }
        return result.isEmpty ? [0] : result
    }
}
