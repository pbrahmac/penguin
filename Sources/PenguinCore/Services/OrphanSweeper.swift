import Darwin
import Foundation

public struct PIDRecord: Codable, Sendable, Equatable {
    public var jobID: UUID
    public var pid: Int32
    public var processGroup: Int32
    public var startedAt: TimeInterval
    public var executablePath: String

    public init(jobID: UUID, pid: Int32, processGroup: Int32, startedAt: TimeInterval, executablePath: String) {
        self.jobID = jobID
        self.pid = pid
        self.processGroup = processGroup
        self.startedAt = startedAt
        self.executablePath = executablePath
    }
}

/// Per-job pidfiles plus a launch sweep. A crash or force-quit must not leave
/// yt-dlp or ffmpeg downloading invisibly.
public struct OrphanSweeper: Sendable {
    private let paths: PenguinPaths

    public init(paths: PenguinPaths) {
        self.paths = paths
    }

    public func record(jobID: UUID, pid: Int32, executablePath: String) throws {
        try FileManager.default.createDirectory(at: paths.pidDirectory, withIntermediateDirectories: true)
        let record = PIDRecord(
            jobID: jobID,
            pid: pid,
            processGroup: pid,
            startedAt: Self.startTime(of: pid) ?? Date().timeIntervalSince1970,
            executablePath: executablePath
        )
        let data = try JSONEncoder().encode(record)
        let url = paths.pidFile(jobID: jobID)
        try data.write(to: url, options: [])
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    public func clear(jobID: UUID) {
        try? FileManager.default.removeItem(at: paths.pidFile(jobID: jobID))
    }

    /// Finds live children recorded in pidfiles, verifies their identity via
    /// start time, terminates their process groups, and removes the files.
    @discardableResult
    public func sweep() -> [UUID] {
        let fileManager = FileManager.default
        guard let files = try? fileManager.contentsOfDirectory(at: paths.pidDirectory, includingPropertiesForKeys: nil) else {
            return []
        }
        var cleaned: [UUID] = []
        for file in files where file.pathExtension == "pid" {
            guard let data = try? Data(contentsOf: file),
                  let record = try? JSONDecoder().decode(PIDRecord.self, from: data) else {
                try? fileManager.removeItem(at: file)
                continue
            }
            if isAlive(record), matchesStartTime(record) {
                // The recorded process group is Penguin's own; terminate it.
                kill(-record.processGroup, SIGTERM)
                usleep(500_000)
                if isAlive(record) {
                    kill(-record.processGroup, SIGKILL)
                }
                cleaned.append(record.jobID)
            }
            try? fileManager.removeItem(at: file)
        }
        return cleaned
    }

    /// Removes job temp directories that no longer belong to a job and enforces
    /// the partial-download retention window. Directories in `keeping` survive
    /// so interrupted downloads can resume.
    public func sweepTemporaryDirectories(
        keeping names: Set<String> = [],
        retention: TimeInterval = PartialDownloadStore.defaultRetention
    ) {
        let fileManager = FileManager.default
        let store = PartialDownloadStore(paths: paths, retention: retention)
        store.removeUnknown(keeping: names)
        // Retention is based on the last write, not on whether an old job still
        // appears in the queue, so expired partials are always removed.
        store.flushExpired()
        // Abandoned cookie jars matching Penguin's own naming scheme.
        if let cookies = try? fileManager.contentsOfDirectory(at: paths.cookieDirectory, includingPropertiesForKeys: nil) {
            for file in cookies where file.lastPathComponent.hasPrefix("job-") || file.lastPathComponent.hasPrefix("browser-") {
                try? fileManager.removeItem(at: file)
            }
        }
    }

    private func isAlive(_ record: PIDRecord) -> Bool {
        kill(record.pid, 0) == 0
    }

    private func matchesStartTime(_ record: PIDRecord) -> Bool {
        guard let current = Self.startTime(of: record.pid) else { return false }
        return abs(current - record.startedAt) < 2.0
    }

    /// Process start time from `proc_bsdinfo`. Used to avoid killing an unrelated
    /// process that happens to reuse a stale PID after a reboot.
    static func startTime(of pid: Int32) -> TimeInterval? {
        var info = proc_bsdinfo()
        let size = MemoryLayout<proc_bsdinfo>.size
        let result = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, Int32(size))
        guard result == size else { return nil }
        return TimeInterval(info.pbi_start_tvsec)
    }
}
