import Darwin
import Foundation

public struct StoreNotice: Identifiable, Sendable, Equatable {
    public let id: UUID
    public var message: String
    public var file: String
    public var date: Date

    public init(id: UUID = UUID(), message: String, file: String, date: Date = Date()) {
        self.id = id
        self.message = message
        self.file = file
        self.date = date
    }
}

public enum StoreError: Error, Sendable, Equatable {
    case readOnlyNewerSchema(String)
    case encodingFailed
    case writeFailed(String)
}

/// Single-writer persistence actor. Files are versioned JSON, written atomically
/// (temp file, fsync, rename, directory fsync) and recovered by moving corrupt
/// files aside rather than crashing.
public actor Store {
    public static let currentSchemaVersion = 1
    public static let historyLimit = 200

    private let paths: PenguinPaths
    private let fileManager = FileManager.default
    private var settings: Settings
    private var queue: QueueEnvelope
    private var history: HistoryEnvelope
    private var notices: [StoreNotice]
    private var readOnlyFiles: Set<String> = []

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    public init(paths: PenguinPaths) {
        self.paths = paths
        self.settings = Settings()
        self.queue = QueueEnvelope()
        self.history = HistoryEnvelope()
        self.notices = []
        try? paths.createDirectories()
    }

    /// Opens the store and loads its files. Use this instead of the initializer
    /// so loading happens inside the actor, after initialization.
    public static func open(paths: PenguinPaths) async -> Store {
        let store = Store(paths: paths)
        await store.loadAll()
        return store
    }

    // MARK: - Reads

    public func currentSettings() -> Settings { settings }
    public func currentQueue() -> QueueEnvelope { queue }
    public func currentHistory() -> [HistoryEntry] { history.entries }
    public func currentNotices() -> [StoreNotice] { notices }
    public func isReadOnly(_ file: String) -> Bool { readOnlyFiles.contains(file) }

    public func takeNotices() -> [StoreNotice] {
        let result = notices
        notices.removeAll()
        return result
    }

    // MARK: - Writes

    public func updateSettings(_ newSettings: Settings) throws {
        settings = newSettings
        try write(SettingsEnvelope(settings: newSettings), to: paths.settingsFile)
    }

    public func saveQueue(_ newQueue: QueueEnvelope) throws {
        var bounded = newQueue
        // Queue is bounded to a few hundred jobs.
        if bounded.jobs.count > 500 {
            bounded.jobs = Array(bounded.jobs.suffix(500))
        }
        queue = bounded
        try write(bounded, to: paths.queueFile)
    }

    public func appendHistory(_ entry: HistoryEntry) throws {
        history.entries.insert(entry, at: 0)
        if history.entries.count > Self.historyLimit {
            history.entries = Array(history.entries.prefix(Self.historyLimit))
        }
        try write(history, to: paths.historyFile)
    }

    public func updateHistoryEntry(_ entry: HistoryEntry) throws {
        guard let index = history.entries.firstIndex(where: { $0.id == entry.id }) else { return }
        history.entries[index] = entry
        try write(history, to: paths.historyFile)
    }

    public func removeHistory(id: UUID) throws {
        history.entries.removeAll { $0.id == id }
        try write(history, to: paths.historyFile)
    }

    /// Drops completed entries whose file was deleted from disk. Entries on an
    /// unavailable volume are kept until the folder is reachable again.
    @discardableResult
    public func pruneMissingHistoryFiles() throws -> Int {
        let kept = history.entries.filter { !$0.outputFileIsMissing }
        let removed = history.entries.count - kept.count
        guard removed > 0 else { return 0 }
        let previous = history.entries
        history.entries = kept
        do {
            try write(history, to: paths.historyFile)
        } catch {
            history.entries = previous
            throw error
        }
        return removed
    }

    public func clearHistory() throws {
        history = HistoryEnvelope()
        try write(history, to: paths.historyFile)
    }

    // MARK: - Loading

    private func loadAll() {
        settings = loadSettings()
        queue = loadQueue()
        history = loadHistory()
    }

    private func loadSettings() -> Settings {
        guard let data = readFile(paths.settingsFile) else { return Settings() }
        if isNewerSchema(data, current: Self.currentSchemaVersion) {
            markNewer(paths.settingsFile)
            return Settings()
        }
        do {
            let migrated = try migrate(data, current: Self.currentSchemaVersion)
            return try Self.decoder.decode(SettingsEnvelope.self, from: migrated).settings
        } catch {
            corrupt(paths.settingsFile)
            return Settings()
        }
    }

    private func loadQueue() -> QueueEnvelope {
        guard let data = readFile(paths.queueFile) else { return QueueEnvelope() }
        if isNewerSchema(data, current: Self.currentSchemaVersion) {
            markNewer(paths.queueFile)
            return QueueEnvelope()
        }
        do {
            let migrated = try migrate(data, current: Self.currentSchemaVersion)
            return try Self.decoder.decode(QueueEnvelope.self, from: migrated)
        } catch {
            corrupt(paths.queueFile)
            return QueueEnvelope()
        }
    }

    private func loadHistory() -> HistoryEnvelope {
        guard let data = readFile(paths.historyFile) else { return HistoryEnvelope() }
        if isNewerSchema(data, current: Self.currentSchemaVersion) {
            markNewer(paths.historyFile)
            return HistoryEnvelope()
        }
        do {
            let migrated = try migrate(data, current: Self.currentSchemaVersion)
            var envelope = try Self.decoder.decode(HistoryEnvelope.self, from: migrated)
            if envelope.entries.count > Self.historyLimit {
                envelope.entries = Array(envelope.entries.prefix(Self.historyLimit))
            }
            return envelope
        } catch {
            corrupt(paths.historyFile)
            return HistoryEnvelope()
        }
    }

    private func readFile(_ url: URL) -> Data? {
        guard fileManager.fileExists(atPath: url.path) else { return nil }
        return try? Data(contentsOf: url)
    }

    private func isNewerSchema(_ data: Data, current: Int) -> Bool {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let version = object["schemaVersion"] as? Int else { return false }
        return version > current
    }

    private func markNewer(_ url: URL) {
        let file = url.lastPathComponent
        readOnlyFiles.insert(file)
        notices.append(StoreNotice(
            message: "\(file) was created by a newer version of Penguin. It has been left untouched and read-only.",
            file: file
        ))
    }

    /// Forward-only migration chain. Version 0 was the pre-envelope draft; it is
    /// upgraded by adding the current schemaVersion. Future steps append here.
    private func migrate(_ data: Data, current: Int) throws -> Data {
        guard var object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw StoreError.encodingFailed
        }
        var version = (object["schemaVersion"] as? Int) ?? 0
        while version < current {
            switch version {
            case 0:
                object["schemaVersion"] = 1
            default:
                object["schemaVersion"] = version + 1
            }
            version += 1
        }
        return try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    }

    private func corrupt(_ url: URL) {
        let timestamp = Self.timestamp()
        let destination = url.deletingLastPathComponent()
            .appendingPathComponent("\(url.lastPathComponent).corrupt-\(timestamp)")
        try? fileManager.moveItem(at: url, to: destination)
        notices.append(StoreNotice(
            message: "\(url.lastPathComponent) couldn’t be read. It was moved aside and Penguin started with defaults.",
            file: url.lastPathComponent
        ))
    }

    private static func timestamp() -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: Date()).replacingOccurrences(of: ":", with: "-")
    }

    // MARK: - Atomic writes

    private func write<T: Encodable>(_ value: T, to url: URL) throws {
        if readOnlyFiles.contains(url.lastPathComponent) {
            throw StoreError.readOnlyNewerSchema(url.lastPathComponent)
        }
        guard let data = try? Self.encoder.encode(value) else {
            throw StoreError.encodingFailed
        }
        try? fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let temporary = url.deletingLastPathComponent()
            .appendingPathComponent(".\(url.lastPathComponent).tmp-\(UUID().uuidString)")

        do {
            try data.write(to: temporary, options: [])
            try fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: temporary.path)
            let handle = try FileHandle(forWritingTo: temporary)
            try handle.synchronize()
            try handle.close()
            if fileManager.fileExists(atPath: url.path) {
                _ = try fileManager.replaceItemAt(url, withItemAt: temporary)
            } else {
                try fileManager.moveItem(at: temporary, to: url)
            }
            // fsync the containing directory so the rename is durable.
            let directoryFD = Darwin.open(url.deletingLastPathComponent().path, O_RDONLY)
            if directoryFD >= 0 {
                fsync(directoryFD)
                close(directoryFD)
            }
        } catch {
            try? fileManager.removeItem(at: temporary)
            throw StoreError.writeFailed(error.localizedDescription)
        }
    }
}
