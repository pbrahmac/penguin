import Foundation

/// All filesystem locations Penguin owns. Paths are resolved from `FileManager`,
/// never hard-coded, so tests can substitute a temporary root.
public struct PenguinPaths: Sendable, Equatable {
    public var applicationSupport: URL
    public var caches: URL

    public init(applicationSupport: URL, caches: URL) {
        self.applicationSupport = applicationSupport
        self.caches = caches
    }

    public static func standard(fileManager: FileManager = .default) -> PenguinPaths {
        let support = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        let cachesRoot = fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches", isDirectory: true)
        return PenguinPaths(
            applicationSupport: support.appendingPathComponent("Penguin", isDirectory: true),
            caches: cachesRoot.appendingPathComponent("Penguin", isDirectory: true)
        )
    }

    public static func temporary(root: URL) -> PenguinPaths {
        PenguinPaths(
            applicationSupport: root.appendingPathComponent("Application Support/Penguin", isDirectory: true),
            caches: root.appendingPathComponent("Caches/Penguin", isDirectory: true)
        )
    }

    public var settingsFile: URL { applicationSupport.appendingPathComponent("settings.json") }
    public var queueFile: URL { applicationSupport.appendingPathComponent("queue.json") }
    public var historyFile: URL { applicationSupport.appendingPathComponent("history.json") }
    public var noticesFile: URL { applicationSupport.appendingPathComponent("notices.json") }
    public var logsDirectory: URL { applicationSupport.appendingPathComponent("Logs", isDirectory: true) }
    public var ytDlpCache: URL { caches.appendingPathComponent("yt-dlp", isDirectory: true) }
    public var jobsDirectory: URL { caches.appendingPathComponent("jobs", isDirectory: true) }
    public var tempDirectory: URL { caches.appendingPathComponent("tmp", isDirectory: true) }
    public var cookieDirectory: URL { caches.appendingPathComponent("cookies", isDirectory: true) }
    public var pidDirectory: URL { caches.appendingPathComponent("pids", isDirectory: true) }
    public var probeCache: URL { caches.appendingPathComponent("probes", isDirectory: true) }

    public func jobTempDirectory(jobID: UUID) -> URL {
        jobTempDirectory(name: jobID.uuidString.lowercased())
    }

    /// The persistent working directory for a job. The directory name is stored
    /// on the job so a retry can resume the same partial files.
    public func jobTempDirectory(name: String) -> URL {
        jobsDirectory.appendingPathComponent(name, isDirectory: true)
    }

    public func pidFile(jobID: UUID) -> URL {
        pidDirectory.appendingPathComponent("\(jobID.uuidString.lowercased()).pid")
    }

    /// Creates the directories Penguin needs. Safe to call repeatedly.
    public func createDirectories(fileManager: FileManager = .default) throws {
        let directories = [
            applicationSupport,
            caches,
            logsDirectory,
            ytDlpCache,
            jobsDirectory,
            tempDirectory,
            cookieDirectory,
            pidDirectory,
            probeCache
        ]
        for directory in directories {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        // Penguin-owned directories are private by default.
        for directory in [cookieDirectory, tempDirectory, jobsDirectory, pidDirectory] {
            try? fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        }
    }
}
