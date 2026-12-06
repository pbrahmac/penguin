import Foundation

/// What is currently stored for downloads that can still be resumed.
public struct PartialDownloadSummary: Sendable, Equatable {
    public var count: Int
    public var bytes: Int64

    public init(count: Int = 0, bytes: Int64 = 0) {
        self.count = count
        self.bytes = bytes
    }

    public var isEmpty: Bool { count == 0 }
}

/// Penguin keeps yt-dlp's `.part` and `.ytdl` files in a per-job directory so a
/// retry can continue where the previous attempt stopped. The store removes
/// abandoned directories and enforces a retention window.
public struct PartialDownloadStore: Sendable {
    /// Incomplete downloads are kept for a week after their last write.
    public static let defaultRetention: TimeInterval = 7 * 24 * 60 * 60

    public let directory: URL
    public let retention: TimeInterval

    public init(paths: PenguinPaths, retention: TimeInterval = Self.defaultRetention) {
        self.init(directory: paths.jobsDirectory, retention: retention)
    }

    public init(directory: URL, retention: TimeInterval = Self.defaultRetention) {
        self.directory = directory
        self.retention = retention
    }

    /// Totals for stored partials, ignoring the directories in `excluding`
    /// (typically the download that is running right now).
    public func summary(excluding excluded: Set<String> = []) -> PartialDownloadSummary {
        var result = PartialDownloadSummary()
        for item in jobDirectories() where !excluded.contains(item.name) {
            let bytes = size(of: item.url)
            guard bytes > 0 || containsFiles(item.url) else { continue }
            result.count += 1
            result.bytes += bytes
        }
        return result
    }

    /// Removes directories that no longer belong to a job in the queue.
    @discardableResult
    public func removeUnknown(keeping names: Set<String>) -> Int {
        var removed = 0
        for item in jobDirectories() where !names.contains(item.name) {
            if (try? FileManager.default.removeItem(at: item.url)) != nil {
                removed += 1
            }
        }
        return removed
    }

    /// Removes partials whose newest file is older than the retention window.
    /// `keeping` protects jobs that are still part of the queue.
    @discardableResult
    public func flushExpired(keeping names: Set<String> = [], now: Date = Date()) -> Int {
        let cutoff = now.addingTimeInterval(-retention)
        var removed = 0
        for item in jobDirectories() where !names.contains(item.name) {
            guard let activity = lastActivity(in: item.url), activity < cutoff else { continue }
            if (try? FileManager.default.removeItem(at: item.url)) != nil {
                removed += 1
            }
        }
        return removed
    }

    /// Removes every stored partial except the active download. The caller
    /// decides whether that is safe; running processes must be protected.
    @discardableResult
    public func flushAll(except protected: Set<String> = []) -> Int {
        var removed = 0
        for item in jobDirectories() where !protected.contains(item.name) {
            if (try? FileManager.default.removeItem(at: item.url)) != nil {
                removed += 1
            }
        }
        return removed
    }

    /// The most recent write anywhere inside a job directory. yt-dlp updates
    /// the `.part` file as bytes arrive, so this tracks the last useful activity.
    public func lastActivity(in jobDirectory: URL) -> Date? {
        let fileManager = FileManager.default
        guard let values = try? jobDirectory.resourceValues(forKeys: [.contentModificationDateKey]),
              fileManager.fileExists(atPath: jobDirectory.path) else {
            return nil
        }
        var newest = values.contentModificationDate ?? .distantPast
        if let enumerator = fileManager.enumerator(
            at: jobDirectory,
            includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
            options: []
        ) {
            for case let url as URL in enumerator {
                guard let child = try? url.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey]),
                      child.isRegularFile == true,
                      let date = child.contentModificationDate else { continue }
                newest = max(newest, date)
            }
        }
        return newest
    }

    private func jobDirectories() -> [(name: String, url: URL)] {
        let fileManager = FileManager.default
        guard let entries = try? fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        return entries.compactMap { url in
            guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey]),
                  values.isDirectory == true else { return nil }
            return (url.lastPathComponent, url)
        }
    }

    private func containsFiles(_ jobDirectory: URL) -> Bool {
        let fileManager = FileManager.default
        guard let enumerator = fileManager.enumerator(
            at: jobDirectory,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: []
        ) else {
            return false
        }
        for case let url as URL in enumerator {
            if (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true {
                return true
            }
        }
        return false
    }

    private func size(of jobDirectory: URL) -> Int64 {
        let fileManager = FileManager.default
        var total: Int64 = 0
        if let enumerator = fileManager.enumerator(
            at: jobDirectory,
            includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
            options: []
        ) {
            for case let url as URL in enumerator {
                guard let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
                      values.isRegularFile == true else { continue }
                total += Int64(values.fileSize ?? 0)
            }
        }
        return total
    }
}
