import Foundation

// MARK: - Events and snapshots

public struct ManagerSnapshot: Sendable, Equatable {
    public var jobs: [Job]
    public var activeJobID: UUID?
    public var history: [HistoryEntry]
    public var settings: Settings
    public var dependencies: DependencyStatus
    public var duplicateMatches: [UUID: HistoryEntry]
    public var diskChecks: [UUID: DiskSpaceCheck]
    public var isShuttingDown: Bool

    public init(
        jobs: [Job],
        activeJobID: UUID?,
        history: [HistoryEntry],
        settings: Settings,
        dependencies: DependencyStatus,
        duplicateMatches: [UUID: HistoryEntry] = [:],
        diskChecks: [UUID: DiskSpaceCheck] = [:],
        isShuttingDown: Bool = false
    ) {
        self.jobs = jobs
        self.activeJobID = activeJobID
        self.history = history
        self.settings = settings
        self.dependencies = dependencies
        self.duplicateMatches = duplicateMatches
        self.diskChecks = diskChecks
        self.isShuttingDown = isShuttingDown
    }

    public var activeJob: Job? {
        activeJobID.flatMap { id in jobs.first { $0.id == id } }
    }

    /// Jobs a person can see in the queue, parents before their items.
    public var queuedJobs: [Job] {
        jobs.filter { !$0.state.isTerminal && $0.id != activeJobID }
    }

    public var topLevelJobs: [Job] {
        jobs.filter { $0.parentID == nil }.sorted { $0.createdAt < $1.createdAt }
    }

    public func children(of parentID: UUID) -> [Job] {
        jobs.filter { $0.parentID == parentID }.sorted { $0.createdAt < $1.createdAt }
    }
}

public struct FinishedJob: Sendable, Equatable {
    public var job: Job
    public var outcome: HistoryOutcome
    public var title: String
    public var isCollection: Bool
    public var completedItems: Int
    public var failedItems: Int

    public init(job: Job, outcome: HistoryOutcome, title: String, isCollection: Bool, completedItems: Int = 0, failedItems: Int = 0) {
        self.job = job
        self.outcome = outcome
        self.title = title
        self.isCollection = isCollection
        self.completedItems = completedItems
        self.failedItems = failedItems
    }
}

public enum ManagerEvent: Sendable {
    case snapshot(ManagerSnapshot)
    case progress(jobID: UUID, progress: ProgressSnapshot)
    case finished(FinishedJob)
    case notice(String)
}

public enum ManagerError: Error, Sendable, Equatable {
    case invalidURL(String)
    case missingTools
    case jobNotFound
    case notAllowed(String)

    public var message: String {
        switch self {
        case .invalidURL(let detail): return detail
        case .missingTools: return "Penguin is missing yt-dlp. Open Settings and choose a working executable."
        case .jobNotFound: return "That download is no longer in the queue."
        case .notAllowed(let detail): return detail
        }
    }
}

// MARK: - Manager

/// Single owner of the queue, job state, and the active process. All state
/// changes go through this actor and are validated against `JobState`'s
/// transition table before they are published or persisted.
public actor DownloadManager {
    public nonisolated let events: AsyncStream<ManagerEvent>
    private let continuation: AsyncStream<ManagerEvent>.Continuation

    private let paths: PenguinPaths
    private let toolsDirectory: URL
    private let store: Store
    private let cookieManager: CookieManager
    private let sweeper: OrphanSweeper
    private let partialStore: PartialDownloadStore
    private let sleepAssertion = SleepAssertion()

    private var settings: Settings
    private var dependencies: DependencyStatus
    private var jobs: [Job]
    private var history: [HistoryEntry]

    private var activeJobID: UUID?
    private var activeRunner: ProcessRunner?
    private var activeProbe: ProbeService?
    private var activeCookieLease: CookieLease?
    private var progressEmittedAt: [UUID: Date] = [:]

    private var probeCache: [UUID: ProbeResult] = [:]
    private var pendingCollectionEntries: [UUID: [ProbeEntry]] = [:]
    private var duplicateMatches: [UUID: HistoryEntry] = [:]
    private var diskChecks: [UUID: DiskSpaceCheck] = [:]
    /// Jobs whose duplicate or low-disk warning the person already accepted.
    private var duplicateOverrides: Set<UUID> = []
    private var diskOverrides: Set<UUID> = []

    private var isLoopRunning = false
    private var isShuttingDown = false
    private var partialMaintenanceTask: Task<Void, Never>?
    private var pendingAutomaticRetries: [UUID: Task<Void, Never>] = [:]
    private var lastNotice: String?

    private init(
        paths: PenguinPaths,
        toolsDirectory: URL,
        store: Store,
        settings: Settings,
        dependencies: DependencyStatus,
        jobs: [Job],
        history: [HistoryEntry]
    ) {
        self.paths = paths
        self.toolsDirectory = toolsDirectory
        self.store = store
        self.settings = settings
        self.dependencies = dependencies
        self.jobs = jobs
        self.history = history
        self.cookieManager = CookieManager(paths: paths)
        self.sweeper = OrphanSweeper(paths: paths)
        self.partialStore = PartialDownloadStore(paths: paths)
        let (stream, continuation) = AsyncStream<ManagerEvent>.makeStream(bufferingPolicy: .bufferingNewest(64))
        self.events = stream
        self.continuation = continuation
    }

    // MARK: - Opening

    /// Opens persistence, sweeps orphans, marks previously active jobs as
    /// interrupted, and starts the queue. Interrupted jobs are never retried
    /// automatically.
    public static func open(paths: PenguinPaths, toolsDirectory: URL) async -> DownloadManager {
        try? paths.createDirectories()
        let store = await Store.open(paths: paths)
        let settings = await store.currentSettings()
        let history = await store.currentHistory()
        var queue = await store.currentQueue()

        let manager = DownloadManager(
            paths: paths,
            toolsDirectory: toolsDirectory,
            store: store,
            settings: settings,
            dependencies: .empty,
            jobs: queue.jobs,
            history: history
        )
        await manager.recoverInterrupted(queue: &queue)
        await manager.pruneMissingHistory()
        await manager.refreshDependencies()
        await manager.publish()
        await manager.startQueue()
        await manager.startPartialMaintenance()
        return manager
    }

    private func recoverInterrupted(queue: inout QueueEnvelope) async {
        let sweeper = self.sweeper
        _ = sweeper.sweep()
        // Keep directories that still belong to a queued or finished job so a
        // retry can resume. Unknown directories and expired partials are swept.
        sweeper.sweepTemporaryDirectories(keeping: Set(jobs.map(\.tempDirectoryName)))

        let now = Date()
        var changed = false
        for index in jobs.indices {
            let job = jobs[index]
            switch job.state {
            case .probing, .downloading, .processing, .cancelling:
                jobs[index].state = .interrupted
                jobs[index].finishedAt = now
                jobs[index].updatedAt = now
                jobs[index].error = .make(.interrupted)
                jobs[index].progress = nil
                changed = true
            case .awaitingConfirmation:
                // Probe entries are memory-only; re-probe after relaunch.
                jobs[index].state = .queued
                jobs[index].pendingConfirmation = nil
                jobs[index].updatedAt = now
                changed = true
            default:
                break
            }
        }
        // A parent whose items were interrupted is itself interrupted unless it
        // still has queued items.
        for index in jobs.indices where jobs[index].kind == .collection {
            let parentID = jobs[index].id
            let children = jobs.filter { $0.parentID == parentID }
            guard !children.isEmpty else { continue }
            if jobs[index].state == .downloading {
                jobs[index].state = .interrupted
                jobs[index].finishedAt = now
                jobs[index].updatedAt = now
                jobs[index].error = .make(.interrupted)
                changed = true
            }
        }
        for index in jobs.indices where jobs[index].state == .queued && jobs[index].kind == .collectionItem {
            guard let parentID = jobs[index].parentID,
                  let parent = jobs.first(where: { $0.id == parentID }),
                  parent.state.isTerminal else { continue }
            jobs[index].state = .cancelled
            jobs[index].finishedAt = now
            jobs[index].updatedAt = now
            changed = true
        }

        queue.jobs = jobs
        queue.activeJobID = nil
        queue.interruptedJobIDs = jobs.filter { $0.state == .interrupted }.map(\.id)
        if changed {
            try? await store.saveQueue(queue)
        }
    }

    // MARK: - Queries

    public func snapshot() -> ManagerSnapshot {
        ManagerSnapshot(
            jobs: jobs,
            activeJobID: activeJobID,
            history: history,
            settings: settings,
            dependencies: dependencies,
            duplicateMatches: duplicateMatches,
            diskChecks: diskChecks,
            isShuttingDown: isShuttingDown
        )
    }

    public func currentSettings() -> Settings { settings }
    public func currentJobs() -> [Job] { jobs }
    public func currentHistory() -> [HistoryEntry] { history }
    public func currentDependencies() -> DependencyStatus { dependencies }

    public func probeResult(for jobID: UUID) -> ProbeResult? { probeCache[jobID] }

    public func duplicateMatch(for jobID: UUID) -> HistoryEntry? { duplicateMatches[jobID] }
    public func diskCheck(for jobID: UUID) -> DiskSpaceCheck? { diskChecks[jobID] }

    public func yabSpaces() -> [YabSpace] {
        (try? YabCookieSource().spaces()) ?? []
    }

    public func checkYabAccess() async -> YabAccessCheck {
        await cookieManager.checkYabAccess(spaceID: settings.yabSpaceID)
    }

    // MARK: - Enqueue

    /// Adds a URL to the queue. The probe happens in the worker loop, so the UI
    /// can keep accepting links while a download runs.
    ///
    /// `autoStart` (the `penguin://` `auto=1` parameter) skips the preview
    /// confirmation — but only when the person enabled
    /// `Settings.allowURLSchemeAutoDownload`; otherwise it behaves exactly
    /// like a plain enqueue. Skipping the preview never skips the other
    /// confirmations: collections, duplicates, and low-disk warnings still
    /// park the job for a decision.
    ///
    /// `destinationFolder` (the `penguin://destination=` parameter) pins this
    /// job to a folder instead of the Settings destination. It is stored on
    /// the job, so retries and collection children keep it. A path that
    /// already exists as a file is rejected here; a missing folder is created
    /// when the download starts, like the Settings destination.
    @discardableResult
    public func enqueue(
        url rawURL: String,
        mode: MediaMode? = nil,
        preset: VideoPreset? = nil,
        maxHeight: Int? = nil,
        audioFormat: AudioFormat? = nil,
        clip: ClipRange? = nil,
        forceCollection: Bool = false,
        collectionLimit: Int? = nil,
        autoStart: Bool = false,
        destinationFolder: String? = nil
    ) async throws -> UUID {
        if forceCollection, clip != nil {
            throw ManagerError.notAllowed("Clips are available for single videos, not playlists or channels.")
        }
        let normalized: String
        switch URLValidation.normalize(rawURL) {
        case .success(let value):
            normalized = value
        case .failure(let reason):
            throw ManagerError.invalidURL(reason.message)
        }

        let cleanedDestination = destinationFolder?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedDestination = (cleanedDestination?.isEmpty ?? true) ? nil : cleanedDestination
        if let resolvedDestination {
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: resolvedDestination, isDirectory: &isDirectory), !isDirectory.boolValue {
                throw ManagerError.notAllowed("That destination is a file, not a folder.")
            }
        }

        var job = Job(
            urlString: normalized,
            kind: forceCollection ? .collection : .single,
            mode: mode ?? settings.mediaMode,
            preset: preset ?? settings.videoPreset,
            maxHeight: maxHeight ?? settings.effectiveMaxHeight,
            audioFormat: audioFormat ?? settings.audioFormat,
            clip: clip,
            destinationFolder: resolvedDestination,
            previewConfirmed: autoStart && settings.allowURLSchemeAutoDownload
        )
        if forceCollection {
            job.collection = CollectionPlan(requestedLimit: collectionLimit ?? 10)
        } else if let collectionLimit {
            job.collection = CollectionPlan(requestedLimit: collectionLimit, confirmed: true)
        }
        jobs.append(job)
        dedupeHistoryReferences()
        await persistQueue()
        await publish()
        await startQueue()
        return job.id
    }

    public func setSettings(_ newSettings: Settings) async {
        settings = newSettings
        do {
            try await store.updateSettings(newSettings)
        } catch {
            PenguinLog.persistence.error("Could not save settings: \(String(describing: error), privacy: .public)")
            emit(.notice("Penguin couldn’t save your settings. Check that \(paths.applicationSupport.path) is writable."))
        }
        await cookieManager.invalidateBrowserCache()
        await refreshDependencies()
        await publish()
    }

    public func refreshDependencies() async {
        let manager = DependencyManager(paths: paths, toolsDirectory: toolsDirectory)
        dependencies = await manager.resolve(settings: settings)
        await publish()
    }

    // MARK: - User actions

    /// Changes quality/format choices on a job that has not started yet.
    public func updateOptions(
        jobID: UUID,
        mode: MediaMode? = nil,
        preset: VideoPreset? = nil,
        maxHeight: Int? = nil,
        audioFormat: AudioFormat? = nil
    ) async {
        guard let index = jobIndex(jobID), !jobs[index].state.isActive else { return }
        if let mode { jobs[index].mode = mode }
        if let preset { jobs[index].preset = preset }
        if let maxHeight { jobs[index].maxHeight = maxHeight }
        if let audioFormat { jobs[index].audioFormat = audioFormat }
        jobs[index].updatedAt = Date()
        if let probe = probeCache[jobID] {
            jobs[index].estimatedBytes = probe.estimatedBytes(
                mode: jobs[index].mode,
                preset: jobs[index].preset,
                maxHeight: jobs[index].maxHeight,
                audioFormat: jobs[index].audioFormat,
                clip: jobs[index].clip
            )
        }
        await persistQueue()
        await publish()
    }

    /// Confirms a preview together with the range chosen in its clip editor.
    /// Passing nil downloads the whole item. The manager re-validates and
    /// clamps the end against the probed duration, so a stale preview cannot
    /// send an impossible range to yt-dlp.
    public func confirmPreview(jobID: UUID, clip: ClipRange?) async {
        guard let index = jobIndex(jobID), jobs[index].state == .awaitingConfirmation,
              jobs[index].pendingConfirmation == .preview else { return }

        if let clip {
            guard let clamped = clip.clamped(to: probeCache[jobID]?.duration) else {
                fail(jobID: jobID, error: .make(.invalidClip))
                await persistQueue()
                await publish()
                return
            }
            jobs[index].clip = clamped
        } else {
            jobs[index].clip = nil
        }
        if let probe = probeCache[jobID] {
            jobs[index].estimatedBytes = probe.estimatedBytes(
                mode: jobs[index].mode,
                preset: jobs[index].preset,
                maxHeight: jobs[index].maxHeight,
                audioFormat: jobs[index].audioFormat,
                clip: jobs[index].clip
            )
        }
        await confirm(jobID: jobID)
    }

    /// Confirms a pending duplicate, disk-space warning, or collection plan.
    public func confirm(jobID: UUID, collectionLimit: Int? = nil) async {
        guard let index = jobIndex(jobID) else { return }
        guard jobs[index].state == .awaitingConfirmation else { return }

        switch jobs[index].pendingConfirmation {
        case .preview:
            jobs[index].previewConfirmed = true
            jobs[index].pendingConfirmation = nil
            _ = transition(&jobs[index], to: .queued)
            await persistQueue()
            await publish()
            await startQueue()
        case .collection:
            await confirmCollection(index: index, limit: collectionLimit)
        case .duplicate:
            duplicateMatches[jobID] = nil
            duplicateOverrides.insert(jobID)
            jobs[index].pendingConfirmation = nil
            _ = transition(&jobs[index], to: .queued)
            await persistQueue()
            await publish()
            await startQueue()
        case .lowDiskSpace, .playlistContainer:
            diskChecks[jobID] = nil
            if jobs[index].pendingConfirmation == .lowDiskSpace {
                diskOverrides.insert(jobID)
            }
            jobs[index].pendingConfirmation = nil
            _ = transition(&jobs[index], to: .queued)
            await persistQueue()
            await publish()
            await startQueue()
        case nil:
            break
        }
    }

    private func confirmCollection(index: Int, limit: Int?) async {
        let parentID = jobs[index].id
        let requested = limit ?? jobs[index].collection?.requestedLimit ?? 10
        guard let entries = pendingCollectionEntries[parentID], !entries.isEmpty else {
            jobs[index].pendingConfirmation = nil
            _ = transition(&jobs[index], to: .queued)
            await persistQueue()
            await publish()
            await startQueue()
            return
        }

        var children: [Job] = []
        var skipped = 0
        for entry in entries.prefix(max(requested, 1)) {
            guard let entryURL = entry.urlString, !entryURL.isEmpty else {
                skipped += 1
                continue
            }
            var child = Job(
                parentID: parentID,
                urlString: entryURL,
                kind: .collectionItem,
                mode: jobs[index].mode,
                preset: jobs[index].preset,
                maxHeight: jobs[index].maxHeight,
                audioFormat: jobs[index].audioFormat,
                destinationFolder: jobs[index].destinationFolder
            )
            child.title = entry.title
            child.duration = entry.duration
            child.thumbnailURLString = entry.thumbnailURLString
            child.mediaID = entry.id
            children.append(child)
        }

        if skipped > 0 {
            jobs[index].warnings.append("\(skipped) item\(skipped == 1 ? "" : "s") didn’t include a downloadable link and were skipped.")
        }
        guard !children.isEmpty else {
            jobs[index].pendingConfirmation = nil
            jobs[index].error = .make(.probeFailure, message: "This collection didn’t include any downloadable items.")
            _ = transition(&jobs[index], to: .failed)
            pendingCollectionEntries[parentID] = nil
            await persistQueue()
            await publish()
            return
        }

        pendingCollectionEntries[parentID] = nil
        jobs[index].pendingConfirmation = nil
        jobs[index].childIDs = children.map(\.id)
        jobs[index].collection = CollectionPlan(
            requestedLimit: requested,
            detectedEntryCount: jobs[index].collection?.detectedEntryCount,
            truncated: jobs[index].collection?.truncated ?? false,
            confirmed: true,
            totalChildren: children.count
        )
        _ = transition(&jobs[index], to: .downloading)
        jobs.append(contentsOf: children)
        await persistQueue()
        await publish()
        await startQueue()
    }

    /// Cancels an active download or skips a queued collection item. Removing a
    /// queued job is `remove(jobID:)`.
    public func cancel(jobID: UUID) async {
        guard let index = jobIndex(jobID) else { return }
        switch jobs[index].state {
        case .queued, .awaitingConfirmation:
            _ = transition(&jobs[index], to: .cancelled)
            jobs[index].error = .make(.cancelled)
            clearRunArtifacts(jobID: jobID)
            await persistQueue()
            await publish()
        case .probing:
            if let probe = activeProbe { await probe.cancel() }
        case .downloading, .processing:
            _ = transition(&jobs[index], to: .cancelling)
            await publish()
            if let runner = activeRunner { await runner.cancel() }
        case .cancelling, .cancelled, .failed, .completed, .completedWithFailures, .interrupted:
            break
        }
    }

    /// Cancelling a collection parent stops the active item and skips the rest.
    public func cancelCollection(jobID parentID: UUID) async {
        guard let parentIndex = jobIndex(parentID), jobs[parentIndex].kind == .collection else {
            await cancel(jobID: parentID)
            return
        }
        if jobs[parentIndex].state == .queued || jobs[parentIndex].state == .awaitingConfirmation {
            _ = transition(&jobs[parentIndex], to: .cancelled)
            jobs[parentIndex].error = .make(.cancelled)
            pendingCollectionEntries[parentID] = nil
            for childIndex in jobs.indices where jobs[childIndex].parentID == parentID && !jobs[childIndex].state.isTerminal {
                jobs[childIndex].state = .cancelled
                jobs[childIndex].error = .make(.cancelled)
                jobs[childIndex].finishedAt = Date()
            }
            clearRunArtifacts(jobID: parentID)
            await persistQueue()
            await publish()
            return
        }
        guard jobs[parentIndex].state == .downloading else { return }
        for childIndex in jobs.indices where jobs[childIndex].parentID == parentID && !jobs[childIndex].state.isTerminal {
            jobs[childIndex].state = .cancelled
            jobs[childIndex].finishedAt = Date()
            jobs[childIndex].updatedAt = Date()
        }
        if let active = activeJobID, jobs.first(where: { $0.id == active })?.parentID == parentID {
            await cancel(jobID: active)
        }
        jobs[parentIndex].state = .cancelled
        jobs[parentIndex].finishedAt = Date()
        jobs[parentIndex].updatedAt = Date()
        jobs[parentIndex].error = .make(.cancelled)
        jobs[parentIndex].progress = nil
        await persistQueue()
        await publish()
    }

    public func remove(jobID: UUID) async {
        guard let job = jobs.first(where: { $0.id == jobID }) else { return }
        if job.state.isActive {
            await cancel(jobID: jobID)
            return
        }
        if jobID == activeJobID { return }
        let removed = jobs.filter { $0.id == jobID || $0.parentID == jobID }
        for removedJob in removed {
            cancelAutomaticRetry(for: removedJob.id)
            forgetConfirmation(for: removedJob.id)
        }
        jobs.removeAll { $0.id == jobID || $0.parentID == jobID }
        pendingCollectionEntries[jobID] = nil
        probeCache[jobID] = nil
        removeUnusedPartials(for: removed)
        await persistQueue()
        await publish()
    }

    public func clearFinished() async {
        let removed = jobs.filter { $0.state.isTerminal && $0.id != activeJobID }
        for job in removed {
            cancelAutomaticRetry(for: job.id)
            forgetConfirmation(for: job.id)
        }
        jobs.removeAll { $0.state.isTerminal && $0.id != activeJobID }
        removeUnusedPartials(for: removed)
        await persistQueue()
        await publish()
    }

    /// Explicit retry. Creates a fresh job so history keeps the original outcome;
    /// it reuses the original temp directory, so a retry resumes partial files.
    @discardableResult
    public func retry(jobID: UUID) async -> UUID? {
        guard let job = jobs.first(where: { $0.id == jobID }) else { return nil }
        cancelAutomaticRetry(for: jobID)
        forgetConfirmation(for: jobID)
        var copy = Job(
            urlString: job.urlString,
            kind: job.kind == .collection ? .collection : .single,
            mode: job.mode,
            preset: job.preset,
            maxHeight: job.maxHeight,
            audioFormat: job.audioFormat,
            clip: job.clip,
            tempDirectoryName: job.tempDirectoryName
        )
        copy.title = job.title
        copy.uploader = job.uploader
        copy.duration = job.duration
        copy.thumbnailURLString = job.thumbnailURLString
        copy.mediaID = job.mediaID
        copy.webpageURLString = job.webpageURLString
        copy.destinationFolder = job.destinationFolder
        copy.retryOf = job.id
        if job.kind == .collection {
            copy.collection = CollectionPlan(requestedLimit: job.collection?.requestedLimit ?? 10)
        }
        jobs.append(copy)
        await persistQueue()
        await publish()
        await startQueue()
        return copy.id
    }

    /// Offers to expand a "watch URL with list" into its playlist.
    @discardableResult
    public func expandPlaylist(jobID: UUID, limit: Int = 10) async -> UUID? {
        guard let job = jobs.first(where: { $0.id == jobID }) else { return nil }
        return try? await enqueue(
            url: job.urlString,
            mode: job.mode,
            preset: job.preset,
            maxHeight: job.maxHeight,
            audioFormat: job.audioFormat,
            forceCollection: true,
            collectionLimit: limit,
            destinationFolder: job.destinationFolder
        )
    }

    public func removeHistory(id: UUID) async {
        do {
            try await store.removeHistory(id: id)
            history = await store.currentHistory()
            await publish()
        } catch {
            emit(.notice("Penguin couldn’t update history."))
        }
    }

    public func clearHistory() async {
        do {
            try await store.clearHistory()
            history = await store.currentHistory()
            await publish()
        } catch {
            emit(.notice("Penguin couldn’t clear history."))
        }
    }

    /// Called on confirmed quit. Stops children, marks the active job interrupted,
    /// deletes its temp directory, and persists. Queued jobs stay queued.
    public func shutdown() async {
        guard !isShuttingDown else { return }
        isShuttingDown = true
        await publish()
        if let probe = activeProbe { await probe.cancel() }
        if let runner = activeRunner { await runner.cancel() }

        let deadline = Date().addingTimeInterval(10)
        while activeJobID != nil && Date() < deadline {
            try? await Task.sleep(for: .milliseconds(100))
        }
        if let activeJobID, let index = jobIndex(activeJobID), !jobs[index].state.isTerminal {
            jobs[index].state = .interrupted
            jobs[index].error = .make(.interrupted)
            jobs[index].finishedAt = Date()
            jobs[index].updatedAt = Date()
            // Keep the partial files so the next launch can resume.
            clearRunArtifacts(jobID: activeJobID)
        }
        partialMaintenanceTask?.cancel()
        partialMaintenanceTask = nil
        for task in pendingAutomaticRetries.values { task.cancel() }
        pendingAutomaticRetries.removeAll()
        self.activeJobID = nil
        await persistQueue()
        await publish()
        continuation.finish()
    }

    // MARK: - Work loop

    private func startQueue() async {
        guard !isLoopRunning, !isShuttingDown else { return }
        isLoopRunning = true
        Task { await self.runLoop() }
    }

    private func runLoop() async {
        while !isShuttingDown {
            guard let next = nextRunnableJob() else { break }
            await process(jobID: next)
        }
        isLoopRunning = false
        activeJobID = nil
        await persistQueue()
        await publish()
        // A job may have been enqueued in the window between the last check and
        // clearing the flag; never leave it stranded.
        if nextRunnableJob() != nil {
            await startQueue()
        }
    }

    private func nextRunnableJob() -> UUID? {
        for job in jobs where job.state == .queued {
            if job.kind == .collectionItem {
                guard let parent = jobs.first(where: { $0.id == job.parentID }) else { continue }
                if parent.state == .downloading { return job.id }
                continue
            }
            return job.id
        }
        return nil
    }

    private func process(jobID: UUID) async {
        guard let index = jobIndex(jobID), jobs[index].state == .queued else { return }
        activeJobID = jobID
        defer { activeJobID = nil }

        if jobs[index].kind == .collectionItem {
            await download(jobID: jobID)
            return
        }

        // A file deleted while Penguin was running must not block a fresh
        // download through a stale duplicate entry.
        await pruneMissingHistory()

        let probe: ProbeResult
        if let cached = probeCache[jobID] {
            probe = cached
        } else {
            _ = transition(&jobs[index], to: .probing)
            await persistQueue()

            guard let tools = dependencies.resolvedTools else {
                fail(jobID: jobID, error: .make(.missingDependency))
                await persistQueue()
                await publish()
                return
            }
            let forcedCollection = jobs[index].collection != nil
            let limit = jobs[index].collection?.requestedLimit ?? 50
            let proxy = NetworkConfig.effectiveProxy(settings: settings)
            if let note = proxy.note { emit(.notice(note)) }
            let service = ProbeService(paths: paths)
            activeProbe = service
            defer { activeProbe = nil }
            do {
                probe = try await service.probe(
                    url: jobs[index].urlString,
                    settings: settings,
                    tools: tools,
                    proxy: proxy.urlString,
                    playlist: forcedCollection,
                    collectionLimit: limit
                )
            } catch let failure as ProbeFailure {
                switch failure {
                case .cancelled:
                    markCancelled(jobID: jobID)
                case .timeout:
                    fail(jobID: jobID, error: .make(.probeTimeout))
                case .downloadError(let error):
                    fail(jobID: jobID, error: error)
                }
                await persistQueue()
                await publish()
                return
            } catch {
                fail(jobID: jobID, error: .make(.probeFailure))
                await persistQueue()
                await publish()
                return
            }
            probeCache[jobID] = probe
        }

        guard let index = jobIndex(jobID) else { return }
        apply(probe: probe, to: &jobs[index])

        // Live and upcoming media cannot start a download (D8).
        switch probe.liveState {
        case .live:
            fail(jobID: jobID, error: .make(.liveStream))
            await persistQueue()
            await publish()
            return
        case .upcoming:
            fail(jobID: jobID, error: .make(.upcoming))
            await persistQueue()
            await publish()
            return
        case .postLive:
            fail(jobID: jobID, error: .make(.postLive))
            await persistQueue()
            await publish()
            return
        case .notLive, .wasLive, .unknown:
            break
        }

        let forcedCollection = jobs[index].collection != nil
        if probe.isCollection || (forcedCollection && !probe.entries.isEmpty) {
            // Clipping is a single-item operation. A link that turns out to be
            // a collection drops the range before the confirmation card.
            jobs[index].clip = nil
            jobs[index].estimatedBytes = probe.estimatedBytes(
                mode: jobs[index].mode,
                preset: jobs[index].preset,
                maxHeight: jobs[index].maxHeight,
                audioFormat: jobs[index].audioFormat
            )
            guard !probe.entries.isEmpty else {
                fail(jobID: jobID, error: .make(.probeFailure, message: "Penguin couldn’t read this collection’s items. Try again later."))
                await persistQueue()
                await publish()
                return
            }
            pendingCollectionEntries[jobID] = probe.entries
            jobs[index].collection = CollectionPlan(
                requestedLimit: jobs[index].collection?.requestedLimit ?? min(probe.entries.count, 10),
                detectedEntryCount: probe.entryCount,
                truncated: probe.entriesTruncated,
                confirmed: false,
                totalChildren: 0
            )
            jobs[index].pendingConfirmation = .collection
            _ = transition(&jobs[index], to: .awaitingConfirmation)
            await persistQueue()
            await publish()
            return
        }

        // Re-validate a persisted or retried range against this probe. A range
        // that no longer fits fails visibly instead of silently downloading
        // the whole item. Collections have already dropped their range above.
        if let clip = jobs[index].clip {
            guard let clamped = clip.clamped(to: probe.duration) else {
                jobs[index].clip = nil
                fail(jobID: jobID, error: .make(.invalidClip))
                await persistQueue()
                await publish()
                return
            }
            jobs[index].clip = clamped
            jobs[index].estimatedBytes = probe.estimatedBytes(
                mode: jobs[index].mode,
                preset: jobs[index].preset,
                maxHeight: jobs[index].maxHeight,
                audioFormat: jobs[index].audioFormat,
                clip: clamped
            )
        }

        // Preview first: people see the title, thumbnail, duration, and quality
        // before anything is downloaded.
        if !jobs[index].previewConfirmed {
            jobs[index].pendingConfirmation = .preview
            _ = transition(&jobs[index], to: .awaitingConfirmation)
            await persistQueue()
            await publish()
            return
        }

        // Duplicate detection: same media ID already delivered or queued.
        // "Download Again" records an override so the next pass downloads.
        if !duplicateOverrides.contains(jobID), let duplicate = findDuplicate(for: jobs[index]) {
            duplicateMatches[jobID] = duplicate
            jobs[index].pendingConfirmation = .duplicate
            _ = transition(&jobs[index], to: .awaitingConfirmation)
            await persistQueue()
            await publish()
            return
        }

        // Low disk check (estimation only; never blocks without confirmation).
        let estimate = probe.estimatedBytes(
            mode: jobs[index].mode,
            preset: jobs[index].preset,
            maxHeight: jobs[index].maxHeight,
            audioFormat: jobs[index].audioFormat,
            clip: jobs[index].clip
        )
        jobs[index].estimatedBytes = estimate
        let check = DiskSpaceChecker.check(
            estimatedBytes: estimate,
            destination: destinationURL(for: jobs[index]),
            temp: paths.tempDirectory
        )
        if check.isLow && !diskOverrides.contains(jobID) {
            diskChecks[jobID] = check
            jobs[index].pendingConfirmation = .lowDiskSpace
            _ = transition(&jobs[index], to: .awaitingConfirmation)
            await persistQueue()
            await publish()
            return
        }

        await download(jobID: jobID)
    }

    // MARK: - Download

    private func download(jobID: UUID) async {
        guard let index = jobIndex(jobID) else { return }
        guard let tools = dependencies.resolvedTools else {
            fail(jobID: jobID, error: .make(.missingDependency))
            await persistQueue()
            await publish()
            return
        }

        do {
            try ensureDestinationAvailable(for: jobs[index])
        } catch {
            fail(jobID: jobID, error: .make(.destinationUnavailable))
            await persistQueue()
            await publish()
            return
        }

        _ = transition(&jobs[index], to: .downloading)
        jobs[index].startedAt = jobs[index].startedAt ?? Date()
        jobs[index].error = nil
        if jobs[index].clip != nil {
            jobs[index].progress = ProgressSnapshot(stage: .cutting, detail: "Cutting the requested range…")
        } else {
            jobs[index].progress = ProgressSnapshot(stage: .downloading, detail: "Starting…")
        }
        await persistQueue()
        await publish()

        let proxy = NetworkConfig.effectiveProxy(settings: settings)
        let lease: CookieLease?
        do {
            lease = try await cookieManager.prepare(
                settings: settings,
                url: URL(string: jobs[index].webpageURLString ?? jobs[index].urlString) ?? URL(string: "https://example.invalid")!,
                tools: tools,
                proxy: proxy.urlString
            )
        } catch let error as CookiePreparationError {
            fail(jobID: jobID, error: error.error)
            await persistQueue()
            await publish()
            return
        } catch {
            fail(jobID: jobID, error: .make(.cookieExtraction))
            await persistQueue()
            await publish()
            return
        }

        guard let index = jobIndex(jobID) else { return }
        let nonce = "pgn" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        let parser = ProgressParser(nonce: nonce)
        let stream = DownloadStreamState()
        let clipLength = jobs[index].clip?.duration
        lastStderrLines = []
        let invocation = ArgumentBuilder.downloadInvocation(
            job: jobs[index],
            settings: settings,
            tools: tools,
            paths: paths,
            cookieJar: lease?.url,
            nonce: nonce,
            proxy: proxy.urlString
        )

        let tempDirectory = paths.jobTempDirectory(name: jobs[index].tempDirectoryName)
        do {
            try FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: tempDirectory.path)
        } catch {
            await cookieManager.release(lease)
            fail(jobID: jobID, error: .make(.permissionDenied))
            await persistQueue()
            await publish()
            return
        }

        let runner = ProcessRunner()
        activeRunner = runner
        activeCookieLease = lease
        // Cancellation can arrive in the window between "downloading" and the
        // runner being created (cookie preparation, persistence). Honour it
        // before the child starts.
        if jobs[index].state == .cancelling {
            await runner.cancel()
        }
        sleepAssertion.begin()
        let sweeper = self.sweeper

        let poller = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else { return }
                await self?.applyLive(stream, jobID: jobID)
            }
        }

        let exit: ProcessExit
        do {
            exit = try await runner.run(
                ProcessSpec(
                    executable: invocation.executable,
                    arguments: invocation.arguments,
                    environment: invocation.environment,
                    workingDirectory: tempDirectory
                ),
                onStarted: { pid in
                    try? sweeper.record(jobID: jobID, pid: pid, executablePath: invocation.executable.path)
                },
                onEvent: { event in
                    switch event {
                    case .stdoutLine(let line), .stderrLine(let line):
                        // A ranged download is cut by ffmpeg, which reports its
                        // own media time on stderr. yt-dlp emits no incremental
                        // download record for this phase.
                        if let clipLength, clipLength > 0,
                           let cut = FFmpegProgressParser.parse(line) {
                            stream.ingestCut(cut)
                        } else if let record = parser.parse(line) {
                            stream.ingest(record)
                        } else if !line.isEmpty {
                            stream.ingestPlain(line)
                        }
                    }
                }
            )
        } catch let error as ProcessError {
            poller.cancel()
            finishActiveRun(jobID: jobID, lease: lease)
            absorb(stream, jobID: jobID)
            switch error {
            case .spawnFailed:
                fail(jobID: jobID, error: .make(.missingDependency, detail: "yt-dlp could not be launched."))
            case .timeout:
                fail(jobID: jobID, error: .make(.interrupted))
            case .alreadyRunning:
                fail(jobID: jobID, error: .make(.unknown))
            }
            await persistQueue()
            await publish()
            return
        } catch {
            poller.cancel()
            finishActiveRun(jobID: jobID, lease: lease)
            absorb(stream, jobID: jobID)
            fail(jobID: jobID, error: .make(.unknown))
            await persistQueue()
            await publish()
            return
        }

        poller.cancel()
        applyLive(stream, jobID: jobID)
        finishActiveRun(jobID: jobID, lease: lease)
        absorb(stream, jobID: jobID)

        guard let index = jobIndex(jobID) else { return }
        if isShuttingDown {
            jobs[index].state = .interrupted
            jobs[index].error = .make(.interrupted)
            jobs[index].finishedAt = Date()
            clearRunArtifacts(jobID: jobID)
            await persistQueue()
            await publish()
            return
        }
        if exit.wasCancelled || jobs[index].state == .cancelling {
            markCancelled(jobID: jobID)
            clearRunArtifacts(jobID: jobID)
            await finalize(jobID: jobID)
            return
        }
        if !exit.succeeded {
            let error = ErrorClassifier.classify(
                exitStatus: exit.code,
                stderrLines: jobs[index].warnings + lastStderrLines
            ) ?? .make(.unknown, detail: lastStderrLines.joined(separator: "\n"))
            fail(jobID: jobID, error: error)
            clearRunArtifacts(jobID: jobID)
            await finalize(jobID: jobID)
            return
        }

        // A successful process may still have produced no file (for example an
        // extractor that skipped). Verify rather than assume.
        let outputURL = jobs[index].outputPath.map { URL(fileURLWithPath: $0) }
            ?? findProducedFile(in: destinationURL(for: jobs[index]), newerThan: jobs[index].startedAt)
        guard let outputURL, FileManager.default.fileExists(atPath: outputURL.path) else {
            fail(jobID: jobID, error: .make(.unknown, message: "The download finished, but Penguin couldn’t find the file it produced. Check the destination folder."))
            clearRunArtifacts(jobID: jobID)
            await finalize(jobID: jobID)
            return
        }

        jobs[index].outputPath = outputURL.path
        let info = await MediaInspector(paths: paths).inspect(file: outputURL, ffprobe: tools.ffprobe)
        if let info {
            jobs[index].outputContainer = info.container
            jobs[index].videoCodec = info.videoCodec
            jobs[index].audioCodec = info.audioCodec
            jobs[index].outputFileBytes = info.bytes ?? fileSize(outputURL)
            jobs[index].mayNotPlayInQuickTime = info.mayNotPlayInQuickTime
        } else {
            jobs[index].outputFileBytes = fileSize(outputURL)
            if let ext = jobs[index].outputPath?.split(separator: ".").last.map(String.init) {
                jobs[index].outputContainer = ext
            }
            jobs[index].mayNotPlayInQuickTime =
                jobs[index].mode == .video && (jobs[index].outputPath?.hasSuffix(".mkv") == true || jobs[index].outputPath?.hasSuffix(".webm") == true)
        }
        _ = transition(&jobs[index], to: .completed)
        jobs[index].progress = ProgressSnapshot(
            stage: .finished,
            downloadedBytes: jobs[index].outputFileBytes,
            totalBytes: jobs[index].outputFileBytes,
            fraction: 1.0,
            detail: "Finished"
        )
        // The finished file is in the destination folder, so the partials are
        // no longer needed.
        removeJobTempDirectory(name: jobs[index].tempDirectoryName)
        clearRunArtifacts(jobID: jobID)

        if jobs[index].kind == .collectionItem {
            await finalizeChild(jobID: jobID)
        } else {
            await completeSingle(index: index)
        }
    }

    private var lastStderrLines: [String] = []

    private func finishActiveRun(jobID: UUID, lease: CookieLease?) {
        sleepAssertion.end()
        sweeper.clear(jobID: jobID)
        activeRunner = nil
        activeCookieLease = nil
        Task { await cookieManager.release(lease) }
        // Do not remove the job directory here. If the process failed or was
        // cancelled, its partial files are kept for a resume.
    }

    // MARK: - Event ingestion

    /// Applies the latest machine progress from a running download. Called on a
    /// 250 ms ticker so UI updates are smooth without a task per output line.
    private func applyLive(_ stream: DownloadStreamState, jobID: UUID) {
        guard let index = jobIndex(jobID) else { return }
        let snapshot = stream.snapshot()
        if let pp = snapshot.postProcess, jobs[index].state == .downloading {
            _ = transition(&jobs[index], to: .processing)
            jobs[index].progress = ProgressSnapshot(
                stage: .postprocessing,
                fraction: 1.0,
                detail: postProcessDetail(pp)
            )
        } else if let cut = snapshot.cut, jobs[index].clip != nil,
                  jobs[index].state == .downloading {
            apply(cut: cut, to: &jobs[index])
        } else if let record = snapshot.progress,
                  jobs[index].state == .downloading || jobs[index].state == .processing {
            apply(progress: record, to: &jobs[index])
        }
        maybePublishProgress(jobID: jobID, job: jobs[index])
    }

    private func postProcessDetail(_ pp: PostProcessRecord) -> String {
        switch pp.postprocessor {
        case "MoveFiles": return "Saving to the destination folder…"
        case "Merger": return "Merging video and audio…"
        case "ExtractAudio": return "Converting audio…"
        case "FFmpegMetadata": return "Adding metadata…"
        case "EmbedThumbnail": return "Embedding artwork…"
        default: return pp.postprocessor ?? pp.detail ?? "Finishing…"
        }
    }

    /// Turns ffmpeg's output media time into a fraction of the requested clip,
    /// with an ETA from its realtime speed.
    private func apply(cut: FFmpegProgress, to job: inout Job) {
        guard let clip = job.clip, clip.duration > 0 else { return }
        var snapshot = job.progress ?? ProgressSnapshot(stage: .cutting)
        snapshot.stage = .cutting
        let fraction = min(max(cut.mediaSeconds / clip.duration, 0), 1)
        snapshot.fraction = fraction
        snapshot.elapsedSeconds = cut.elapsedSeconds
        snapshot.speedBytesPerSecond = nil
        if let speed = cut.speed, speed > 0 {
            snapshot.etaSeconds = Int((((1 - fraction) * clip.duration) / speed).rounded())
        } else {
            snapshot.etaSeconds = nil
        }
        snapshot.detail = "Cutting \(ClipTime.format(cut.mediaSeconds, includeMilliseconds: false)) of \(clip.displayLength)"
        job.progress = snapshot
    }

    /// Takes the final stream state after the process exits: the verified output
    /// path, warnings, and the sanitized stderr tail used for classification.
    private func absorb(_ stream: DownloadStreamState, jobID: UUID) {
        guard let index = jobIndex(jobID) else { return }
        let snapshot = stream.snapshot()
        if let path = snapshot.outputPaths.last, !path.isEmpty {
            jobs[index].outputPath = path
        }
        for warning in snapshot.warnings where !jobs[index].warnings.contains(warning) {
            if jobs[index].warnings.count < 8 { jobs[index].warnings.append(warning) }
        }
        lastStderrLines = snapshot.stderr
    }

    private func apply(progress: DownloadProgressRecord, to job: inout Job) {
        var snapshot = job.progress ?? ProgressSnapshot(stage: .downloading)
        if snapshot.stage != .postprocessing && snapshot.stage != .cutting {
            snapshot.stage = .downloading
        }
        snapshot.downloadedBytes = progress.downloadedBytes ?? snapshot.downloadedBytes
        snapshot.totalBytes = progress.totalBytes ?? snapshot.totalBytes ?? progress.totalBytesEstimate
        snapshot.fraction = progress.fraction ?? snapshot.fraction
        snapshot.speedBytesPerSecond = progress.speedBytesPerSecond
        snapshot.etaSeconds = progress.etaSeconds
        snapshot.elapsedSeconds = progress.elapsedSeconds
        if let filename = progress.filename {
            snapshot.detail = URL(fileURLWithPath: filename).lastPathComponent
        }
        if progress.status == "finished" {
            snapshot.fraction = 1.0
        }
        job.progress = snapshot
    }

    private func maybePublishProgress(jobID: UUID, job: Job) {
        let now = Date()
        let last = progressEmittedAt[jobID] ?? .distantPast
        if now.timeIntervalSince(last) < 0.2, let progress = job.progress, progress.fraction != 1.0 {
            return
        }
        progressEmittedAt[jobID] = now
        guard let progress = job.progress else { return }
        emit(.progress(jobID: jobID, progress: progress))
    }

    private func apply(probe: ProbeResult, to job: inout Job) {
        job.title = probe.title
        job.uploader = probe.uploader
        job.duration = probe.duration
        job.thumbnailURLString = probe.thumbnailURLString
        job.mediaID = probe.mediaID
        job.extractor = probe.extractor
        job.webpageURLString = probe.webpageURLString
        job.estimatedBytes = probe.estimatedBytes(
            mode: job.mode,
            preset: job.preset,
            maxHeight: job.maxHeight,
            audioFormat: job.audioFormat,
            clip: job.clip
        )
        job.updatedAt = Date()
    }

    // MARK: - Completion

    private func completeSingle(index: Int) async {
        let job = jobs[index]
        let entry = makeHistoryEntry(from: job, outcome: .completed)
        await appendHistory(entry)
        await persistQueue()
        await publish()
        emit(.finished(FinishedJob(job: job, outcome: .completed, title: job.displayTitle, isCollection: false)))
    }

    private func finalize(jobID: UUID) async {
        guard let index = jobIndex(jobID) else { return }
        if jobs[index].kind == .collectionItem {
            await finalizeChild(jobID: jobID)
        } else {
            let job = jobs[index]
            let outcome: HistoryOutcome
            switch job.state {
            case .completed: outcome = .completed
            case .completedWithFailures: outcome = .completedWithFailures
            case .cancelled: outcome = .cancelled
            case .interrupted: outcome = .interrupted
            default: outcome = .failed
            }
            if outcome != .cancelled || job.outputPath != nil {
                await appendHistory(makeHistoryEntry(from: job, outcome: outcome))
            }
            await persistQueue()
            await publish()
            emit(.finished(FinishedJob(job: job, outcome: outcome, title: job.displayTitle, isCollection: job.kind == .collection)))
        }
    }

    private func finalizeChild(jobID: UUID) async {
        guard let child = jobs.first(where: { $0.id == jobID }), let parentID = child.parentID else {
            await persistQueue()
            await publish()
            return
        }
        await aggregate(parentID: parentID)
    }

    private func aggregate(parentID: UUID) async {
        guard let parentIndex = jobIndex(parentID) else { return }
        let parent = jobs[parentIndex]
        guard parent.state == .downloading else {
            // Parent was cancelled; nothing more to report.
            await persistQueue()
            await publish()
            return
        }
        let children = jobs.filter { $0.parentID == parentID }
        let completed = children.filter { $0.state == .completed }.count
        let failed = children.filter { $0.state == .failed || $0.state == .cancelled || $0.state == .interrupted }.count
        let terminal = children.filter { $0.state.isTerminal }.count

        jobs[parentIndex].collection?.completedChildren = completed
        jobs[parentIndex].collection?.failedChildren = failed
        jobs[parentIndex].updatedAt = Date()

        if !children.isEmpty {
            let fraction = Double(terminal) / Double(children.count)
            jobs[parentIndex].progress = ProgressSnapshot(
                stage: .downloading,
                fraction: fraction,
                detail: "\(terminal) of \(children.count)\(failed > 0 ? " — \(failed) failed" : "")"
            )
        }

        if terminal == children.count && !children.isEmpty {
            let outcome: HistoryOutcome = failed > 0 ? .completedWithFailures : .completed
            _ = transition(&jobs[parentIndex], to: failed > 0 ? .completedWithFailures : .completed)
            jobs[parentIndex].progress = ProgressSnapshot(
                stage: .finished,
                fraction: 1.0,
                detail: failed > 0 ? "\(completed) of \(children.count) downloaded" : "All \(children.count) downloaded"
            )
            let bytes = children.compactMap(\.outputFileBytes).reduce(0, +)
            jobs[parentIndex].outputFileBytes = bytes > 0 ? bytes : nil
            let job = jobs[parentIndex]
            await appendHistory(makeHistoryEntry(from: job, outcome: outcome))
            await persistQueue()
            await publish()
            emit(.finished(FinishedJob(
                job: job,
                outcome: outcome,
                title: job.displayTitle,
                isCollection: true,
                completedItems: completed,
                failedItems: failed
            )))
        } else {
            await persistQueue()
            await publish()
            await startQueue()
        }
    }

    private func appendHistory(_ entry: HistoryEntry) async {
        do {
            try await store.appendHistory(entry)
            history = await store.currentHistory()
        } catch {
            PenguinLog.persistence.error("Could not save history: \(String(describing: error), privacy: .public)")
        }
    }

    private func makeHistoryEntry(from job: Job, outcome: HistoryOutcome) -> HistoryEntry {
        HistoryEntry(
            jobID: job.id,
            title: job.displayTitle,
            host: URLComponents(string: job.webpageURLString ?? job.urlString)?.host ?? "unknown",
            outputPath: job.outputPath,
            mediaID: job.mediaID,
            mode: job.mode,
            clip: job.clip,
            outcome: outcome,
            container: job.outputContainer,
            videoCodec: job.videoCodec,
            audioCodec: job.audioCodec,
            fileBytes: job.outputFileBytes,
            mayNotPlayInQuickTime: job.mayNotPlayInQuickTime,
            errorSummary: job.error?.message
        )
    }

    // MARK: - Failure and cancellation helpers

    private func fail(jobID: UUID, error: DownloadError) {
        guard let index = jobIndex(jobID) else { return }
        jobs[index].error = error
        jobs[index].progress = nil
        if jobs[index].state == .cancelling {
            jobs[index].state = .cancelled
        } else if jobs[index].state.canTransition(to: .failed) {
            jobs[index].state = .failed
        } else {
            jobs[index].state = .failed
        }
        jobs[index].finishedAt = Date()
        jobs[index].updatedAt = Date()
        clearRunArtifacts(jobID: jobID)
        if jobs[index].state == .failed {
            scheduleAutomaticRetryIfNeeded(jobID: jobID, error: error)
        }
    }

    /// Retries one transient network-style failure automatically. The new job
    /// reuses the original temp directory, so it also resumes the partial file.
    private func scheduleAutomaticRetryIfNeeded(jobID: UUID, error: DownloadError) {
        guard !isShuttingDown,
              shouldAutomaticallyRetry(error),
              let index = jobIndex(jobID) else { return }
        let job = jobs[index]
        guard job.kind == .single, job.automaticRetryCount == 0 else { return }

        pendingAutomaticRetries[jobID]?.cancel()
        emit(.notice("The download hit a temporary problem. Retrying in 20 seconds…"))
        pendingAutomaticRetries[jobID] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(20))
            guard !Task.isCancelled, let self else { return }
            await self.performAutomaticRetry(for: jobID)
        }
    }

    private func shouldAutomaticallyRetry(_ error: DownloadError) -> Bool {
        switch error.kind {
        case .network, .dns, .tls, .probeTimeout, .unknown:
            return true
        default:
            return false
        }
    }

    private func performAutomaticRetry(for jobID: UUID) async {
        pendingAutomaticRetries[jobID] = nil
        guard !isShuttingDown,
              let job = jobs.first(where: { $0.id == jobID }),
              job.state == .failed,
              job.kind == .single,
              job.automaticRetryCount == 0 else { return }

        var copy = Job(
            urlString: job.urlString,
            kind: .single,
            mode: job.mode,
            preset: job.preset,
            maxHeight: job.maxHeight,
            audioFormat: job.audioFormat,
            clip: job.clip,
            retryOf: job.id,
            automaticRetryCount: job.automaticRetryCount + 1,
            tempDirectoryName: job.tempDirectoryName
        )
        copy.title = job.title
        copy.uploader = job.uploader
        copy.duration = job.duration
        copy.thumbnailURLString = job.thumbnailURLString
        copy.mediaID = job.mediaID
        copy.webpageURLString = job.webpageURLString
        // Keep an already-confirmed preview so the automatic attempt goes
        // straight back to downloading; failures during probing still show it.
        copy.previewConfirmed = job.previewConfirmed
        copy.destinationFolder = job.destinationFolder
        jobs.append(copy)
        await persistQueue()
        await publish()
        await startQueue()
    }

    private func cancelAutomaticRetry(for jobID: UUID) {
        pendingAutomaticRetries[jobID]?.cancel()
        pendingAutomaticRetries[jobID] = nil
    }

    private func markCancelled(jobID: UUID) {
        guard let index = jobIndex(jobID) else { return }
        jobs[index].state = .cancelled
        jobs[index].error = .make(.cancelled)
        jobs[index].progress = nil
        jobs[index].finishedAt = Date()
        jobs[index].updatedAt = Date()
        clearRunArtifacts(jobID: jobID)
    }

    private func transition(_ job: inout Job, to newState: JobState) -> Bool {
        guard job.state != newState else { return true }
        guard job.state.canTransition(to: newState) else {
            let from = job.state.rawValue
            let to = newState.rawValue
            PenguinLog.app.error("Invalid job transition \(from, privacy: .public) → \(to, privacy: .public)")
            return false
        }
        job.state = newState
        job.updatedAt = Date()
        if newState == .downloading, job.startedAt == nil {
            job.startedAt = Date()
        }
        if newState.isTerminal {
            job.finishedAt = Date()
            job.progress = nil
        }
        return true
    }

    // MARK: - Filesystem

    /// The folder a job downloads to: its explicit `destination=` folder
    /// when a link set one, otherwise the Settings destination.
    private func destinationURL(for job: Job) -> URL {
        job.resolvedDestinationURL(settings: settings)
    }

    private func ensureDestinationAvailable(for job: Job) throws {
        let url = destinationURL(for: job)
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) {
            guard isDirectory.boolValue, FileManager.default.isWritableFile(atPath: url.path) else {
                throw ManagerError.notAllowed("The destination folder isn’t writable.")
            }
        } else {
            do {
                try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            } catch {
                throw ManagerError.notAllowed("The destination folder couldn’t be created.")
            }
        }
    }

    private func clearRunArtifacts(jobID: UUID) {
        sweeper.clear(jobID: jobID)
    }

    private func removeJobTempDirectory(name: String) {
        let url = paths.jobTempDirectory(name: name)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    /// Deletes partials only when no remaining job still points at the same
    /// directory. Retries intentionally share the original job's folder.
    private func removeUnusedPartials(for removedJobs: [Job]) {
        let names = Set(removedJobs.map(\.tempDirectoryName))
        guard !names.isEmpty else { return }
        let stillUsed = Set(jobs.map(\.tempDirectoryName))
        for name in names where !stillUsed.contains(name) {
            removeJobTempDirectory(name: name)
        }
    }

    private var activePartialDirectoryName: String? {
        guard let activeJobID,
              let job = jobs.first(where: { $0.id == activeJobID }),
              !job.state.isTerminal else { return nil }
        return job.tempDirectoryName
    }

    /// Stored partials that can still be resumed, excluding the active download.
    public func partialDownloadSummary() -> PartialDownloadSummary {
        let excluding = activePartialDirectoryName.map { Set([$0]) } ?? []
        return partialStore.summary(excluding: excluding)
    }

    /// Removes stored partials for everything except a download that is running
    /// right now. Queued jobs will simply start from zero on their next attempt.
    @discardableResult
    public func flushPartials() async -> Int {
        let protected = activePartialDirectoryName.map { Set([$0]) } ?? []
        return partialStore.flushAll(except: protected)
    }

    /// Drops history entries whose downloaded file was deleted. Called at
    /// launch, before duplicate checks, periodically, and when history opens.
    @discardableResult
    public func pruneMissingHistory() async -> Int {
        do {
            let removed = try await store.pruneMissingHistoryFiles()
            guard removed > 0 else { return 0 }
            history = await store.currentHistory()
            duplicateMatches = duplicateMatches.filter { !$0.value.outputFileIsMissing }
            await publish()
            return removed
        } catch {
            PenguinLog.persistence.error("Could not prune history: \(String(describing: error), privacy: .public)")
            return 0
        }
    }

    private func forgetConfirmation(for jobID: UUID) {
        duplicateOverrides.remove(jobID)
        diskOverrides.remove(jobID)
        duplicateMatches[jobID] = nil
        diskChecks[jobID] = nil
    }

    private func startPartialMaintenance() {
        partialMaintenanceTask?.cancel()
        partialMaintenanceTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(6 * 60 * 60))
                guard !Task.isCancelled, let self else { return }
                await self.flushExpiredPartials()
                await self.pruneMissingHistory()
            }
        }
    }

    private func flushExpiredPartials() {
        _ = partialStore.flushExpired()
    }

    private func findProducedFile(in directory: URL, newerThan start: Date?) -> URL? {
        guard let start else { return nil }
        let files = (try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey]
        )) ?? []
        return files
            .filter { $0.pathExtension != "part" && $0.pathExtension != "ytdl" }
            .compactMap { url -> (URL, Date)? in
                guard let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey]),
                      values.isRegularFile == true,
                      let date = values.contentModificationDate,
                      date >= start.addingTimeInterval(-5) else { return nil }
                return (url, date)
            }
            .max(by: { $0.1 < $1.1 })?
            .0
    }

    private func fileSize(_ url: URL) -> Int64? {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value
    }

    // MARK: - Duplicates

    private func findDuplicate(for job: Job) -> HistoryEntry? {
        guard let mediaID = job.mediaID, !mediaID.isEmpty else { return nil }
        if let entry = history.first(where: {
            $0.mediaID == mediaID &&
            $0.outcome == .completed &&
            $0.mode == job.mode &&
            $0.clip == job.clip &&
            !$0.outputFileIsMissing
        }) {
            return entry
        }
        // Video and audio of the same media are separate downloads, and so are
        // different clips. A finished job whose file was deleted is not a
        // duplicate either.
        if let existing = jobs.first(where: {
            $0.id != job.id &&
            $0.mediaID == mediaID &&
            $0.mode == job.mode &&
            $0.clip == job.clip &&
            ($0.state == .downloading || ($0.state == .completed && !OutputFileAvailability.isMissing($0.outputPath)))
        }) {
            return HistoryEntry(
                jobID: existing.id,
                title: existing.displayTitle,
                host: URLComponents(string: existing.webpageURLString ?? existing.urlString)?.host ?? "unknown",
                outputPath: existing.outputPath,
                mediaID: existing.mediaID,
                mode: existing.mode,
                clip: existing.clip,
                outcome: .completed
            )
        }
        return nil
    }

    private func dedupeHistoryReferences() {
        // Nothing to prune today; kept as a hook for bounded duplicate state.
    }

    // MARK: - Persistence and publishing

    private func persistQueue() async {
        let envelope = QueueEnvelope(
            jobs: jobs,
            activeJobID: activeJobID,
            interruptedJobIDs: jobs.filter { $0.state == .interrupted }.map(\.id)
        )
        do {
            try await store.saveQueue(envelope)
        } catch {
            PenguinLog.persistence.error("Could not save queue: \(String(describing: error), privacy: .public)")
        }
    }

    private func publish() async {
        emit(.snapshot(snapshot()))
    }

    private func emit(_ event: ManagerEvent) {
        continuation.yield(event)
    }

    private func jobIndex(_ jobID: UUID) -> Int? {
        jobs.firstIndex { $0.id == jobID }
    }
}


/// Thread-safe hand-off between the process pipe reader and the manager. The
/// reader never awaits the actor, so output ordering cannot deadlock the loop.
final class DownloadStreamState: @unchecked Sendable {
    struct Snapshot: Sendable {
        var progress: DownloadProgressRecord?
        var postProcess: PostProcessRecord?
        var cut: FFmpegProgress?
        var outputPaths: [String]
        var warnings: [String]
        var stderr: [String]
    }

    private let lock = NSLock()
    private var progress: DownloadProgressRecord?
    private var postProcess: PostProcessRecord?
    private var cut: FFmpegProgress?
    private var outputPaths: [String] = []
    private var warnings: [String] = []
    private var stderr: [String] = []

    func ingest(_ record: MachineRecord) {
        lock.lock()
        defer { lock.unlock() }
        switch record {
        case .download(let value):
            progress = value
        case .postprocess(let value):
            postProcess = value
        case .outputPath(let value):
            outputPaths.append(value)
        }
    }

    /// The ffmpeg status line for a ranged download. Kept apart from yt-dlp's
    /// machine records because it comes from another process's stderr.
    func ingestCut(_ value: FFmpegProgress) {
        lock.lock()
        defer { lock.unlock() }
        cut = value
    }

    func ingestPlain(_ line: String) {
        lock.lock()
        defer { lock.unlock() }
        stderr.append(line)
        if stderr.count > 60 {
            stderr.removeFirst(stderr.count - 60)
        }
        if line.contains("WARNING:") || line.contains("WARNING ") {
            let warning = Sanitize.redactLogLine(line)
            if !warnings.contains(warning), warnings.count < 8 {
                warnings.append(warning)
            }
        }
    }

    func snapshot() -> Snapshot {
        lock.lock()
        defer { lock.unlock() }
        return Snapshot(
            progress: progress,
            postProcess: postProcess,
            cut: cut,
            outputPaths: outputPaths,
            warnings: warnings,
            stderr: stderr
        )
    }
}
