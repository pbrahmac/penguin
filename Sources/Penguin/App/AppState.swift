import AppKit
import Observation
import PenguinCore
import ServiceManagement
import SwiftUI
import UserNotifications

/// The UI-facing projection of `DownloadManager`. The manager remains the single
/// source of truth; this object only mirrors snapshots and funnels user actions.
@MainActor
@Observable
final class AppState {
    static let shared = AppState()

    var snapshot: ManagerSnapshot
    var isReady = false
    var urlText = ""
    var inlineError: String?
    var notice: String?
    var clipboardSuggestion: String?
    var yabSpaces: [YabSpace] = []
    var yabAccessStatus: String?
    var yabAccessFailed = false
    var notificationsAuthorized = false
    var notificationsDenied = false
    var launchAtLoginError: String?
    var partialDownloads = PartialDownloadSummary()
    var isFlushingPartials = false

    /// Presentation state for the window a `penguin://` link opens. The link
    /// only enqueues a job; the window repeats the ordinary preview, which
    /// remains the consent gate — unless the link carried `auto=1` and the
    /// person opted in (see `incomingLinkAutoStart`).
    private(set) var incomingLinkError: String?
    private(set) var incomingLinkStatus: String?
    private(set) var incomingLinkJobID: UUID?
    /// The tracked link asked to auto-start and Settings allows it. Such a
    /// job never opens the review window for its preview; it may still open
    /// it for a gate auto-start does not skip (collection, duplicate,
    /// low disk) or to report a failure.
    @ObservationIgnored private var incomingLinkAutoStart = false

    @ObservationIgnored var manager: DownloadManager?
    @ObservationIgnored private var eventTask: Task<Void, Never>?
    @ObservationIgnored private var noticeTask: Task<Void, Never>?
    @ObservationIgnored private var deferredSchemeRequests: [URLSchemeRequest] = []
    @ObservationIgnored private var shouldShowIncomingLinkWindow = false
    @ObservationIgnored private var recentSchemeInvocations: [Date] = []
    @ObservationIgnored private var lastSchemeInvocation: (text: String, date: Date)?

    /// A stuck script must not be able to flood the queue, whatever URLs it
    /// sends. Ten links in ten seconds is far beyond any human pace.
    private static let schemeBurstLimit = 10
    private static let schemeBurstWindow: TimeInterval = 10
    /// Repeating the same link (a script polling, say) is ignored for a moment.
    private static let schemeRepeatWindow: TimeInterval = 2

    init() {
        snapshot = ManagerSnapshot(
            jobs: [],
            activeJobID: nil,
            history: [],
            settings: PenguinCore.Settings(),
            dependencies: .empty
        )
        Task { await open() }
    }

    // MARK: - Derived state

    var jobs: [Job] { snapshot.jobs }
    var settings: PenguinCore.Settings { snapshot.settings }
    var dependencies: DependencyStatus { snapshot.dependencies }
    var history: [HistoryEntry] { snapshot.history }
    var activeJob: Job? { snapshot.activeJob }

    var hasActiveWork: Bool {
        jobs.contains { $0.state.isActive }
    }

    var queuedTopLevel: [Job] {
        jobs.filter {
            $0.parentID == nil &&
            !$0.state.isTerminal &&
            $0.state != .awaitingConfirmation &&
            $0.id != snapshot.activeJobID
        }
        .sorted { $0.createdAt < $1.createdAt }
    }

    var pendingJob: Job? {
        jobs
            .filter { $0.state == .awaitingConfirmation && $0.parentID == nil }
            .sorted { $0.createdAt > $1.createdAt }
            .first
    }

    var recentFailures: [Job] {
        jobs
            .filter { $0.parentID == nil && ($0.state == .failed || $0.state == .interrupted) }
            .sorted { ($0.finishedAt ?? $0.updatedAt) > ($1.finishedAt ?? $1.updatedAt) }
            .prefix(2)
            .map { $0 }
    }

    var menuBarSymbol: String {
        if jobs.contains(where: { $0.state == .failed }) && !hasActiveWork {
            return "exclamationmark.triangle"
        }
        if let active = activeJob {
            switch active.state {
            case .probing: return "magnifyingglass"
            case .downloading, .processing: return "arrow.down.circle"
            default: break
            }
        }
        if UpdateController.shared.updateAvailable != nil { return "arrow.triangle.2.circlepath" }
        if jobs.contains(where: { $0.state == .queued }) { return "clock" }
        return "bird"
    }

    var menuBarProgress: Double? {
        guard let active = activeJob, active.state == .downloading else { return nil }
        return active.progress?.fraction
    }

    var menuBarAccessibilityLabel: String {
        if let active = activeJob {
            if let fraction = menuBarProgress {
                return "Penguin, \(active.state.title), \(Int((fraction * 100).rounded())) percent"
            }
            return "Penguin, \(active.state.title)"
        }
        if jobs.contains(where: { $0.state == .failed }) { return "Penguin, attention needed" }
        if let version = UpdateController.shared.updateAvailable {
            return "Penguin, update \(version) available"
        }
        if jobs.contains(where: { $0.state == .queued }) { return "Penguin, downloads queued" }
        return "Penguin"
    }

    var ytDlpStatus: ToolStatus { dependencies.status(.ytDlp) }

    // MARK: - Opening

    private func open() async {
        let paths = PenguinPaths.standard()
        let tools = ToolsLocator.resolve()
        let manager = await DownloadManager.open(paths: paths, toolsDirectory: tools)
        self.manager = manager
        snapshot = await manager.snapshot()
        isReady = true
        refreshPartialDownloads()
        observe(manager)
        acceptDeferredSchemeRequests()
        if shouldShowIncomingLinkWindow { presentIncomingLinkWindow() }
        await NotificationService.shared.refreshAuthorization()
        notificationsAuthorized = NotificationService.shared.isAuthorized
        notificationsDenied = NotificationService.shared.isDenied
        refreshLaunchAtLogin()
        refreshClipboardSuggestion()
        loadYabSpaces()
        UpdateController.shared.configure(
            automaticChecks: snapshot.settings.automaticUpdateChecks,
            automaticallyInstalls: snapshot.settings.automaticallyInstallUpdates,
            hasActiveWork: { [weak self] in self?.hasActiveWork ?? false },
            notifyUpdates: { [weak self] in self?.settings.notifyForUpdates ?? false }
        )
    }

    private func observe(_ manager: DownloadManager) {
        eventTask?.cancel()
        eventTask = Task { [weak self] in
            for await event in manager.events {
                guard let self else { return }
                switch event {
                case .snapshot(let value):
                    self.snapshot = value
                    UpdateController.shared.activeWorkChanged(value.activeJob != nil)
                    self.reconcileIncomingLink()
                case .progress(let jobID, let progress):
                    if let index = self.snapshot.jobs.firstIndex(where: { $0.id == jobID }) {
                        self.snapshot.jobs[index].progress = progress
                        if self.snapshot.jobs[index].state == .downloading && progress.stage == .postprocessing {
                            self.snapshot.jobs[index].state = .processing
                        }
                    }
                case .finished(let finished):
                    self.handleFinished(finished)
                case .notice(let message):
                    self.showNotice(message)
                }
            }
        }
    }

    private func handleFinished(_ finished: FinishedJob) {
        refreshPartialDownloads()
        guard settings.notificationsEnabled, notificationsAuthorized else { return }
        let jobID = finished.job.id
        let path = finished.job.outputPath
        switch finished.outcome {
        case .completed, .completedWithFailures:
            let body: String
            if finished.isCollection {
                body = finished.failedItems > 0
                    ? "\(finished.completedItems) of \(finished.completedItems + finished.failedItems) items downloaded."
                    : "All \(finished.completedItems) items downloaded."
            } else {
                let savedFolder: String
                if let outputPath = finished.job.outputPath {
                    let parent = URL(fileURLWithPath: outputPath).deletingLastPathComponent().lastPathComponent
                    savedFolder = parent.isEmpty ? settings.destinationURL.lastPathComponent : parent
                } else {
                    savedFolder = settings.destinationURL.lastPathComponent
                }
                body = "Saved to \(savedFolder)."
            }
            NotificationService.shared.notify(
                title: finished.title,
                body: body,
                category: NotificationService.completedCategory,
                jobID: jobID,
                path: path
            )
        case .failed, .interrupted:
            NotificationService.shared.notify(
                title: finished.title,
                body: finished.job.error?.message ?? "The download didn’t finish.",
                category: NotificationService.failedCategory,
                jobID: jobID,
                path: path
            )
        case .cancelled:
            break
        }
    }

    /// Routes a notification button or a tap on the notification itself.
    func handleNotificationAction(_ action: String, jobID: UUID?, path: String?) {
        switch action {
        case NotificationService.retryAction:
            if let jobID, let job = jobs.first(where: { $0.id == jobID }) {
                retry(job)
            }
        case NotificationService.openAction:
            if let path {
                NSWorkspace.shared.open(URL(fileURLWithPath: path))
            }
        case NotificationService.showAction:
            revealPath(path)
        default:
            // Tapping the notification body.
            revealPath(path)
        }
    }

    private func revealPath(_ path: String?) {
        guard let path else { return }
        let url = URL(fileURLWithPath: path)
        if FileManager.default.fileExists(atPath: path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            NSWorkspace.shared.open(settings.destinationURL)
        }
    }

    // MARK: - Input actions

    func submitURL() {
        let raw = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        inlineError = nil
        urlText = ""
        Task {
            do {
                _ = try await manager?.enqueue(
                    url: raw,
                    mode: settings.mediaMode,
                    preset: settings.videoPreset,
                    maxHeight: settings.maxHeight,
                    audioFormat: settings.audioFormat
                )
            } catch let error as ManagerError {
                inlineError = error.message
            } catch {
                inlineError = error.localizedDescription
            }
        }
    }

    func pasteFromClipboard() {
        guard let raw = NSPasteboard.general.string(forType: .string) else { return }
        if URLValidation.isValid(raw) {
            urlText = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            inlineError = nil
        } else {
            inlineError = URLValidation.Failure.malformed.message
        }
    }

    func useClipboardSuggestion() {
        guard let suggestion = clipboardSuggestion else { return }
        urlText = suggestion
        clipboardSuggestion = nil
    }

    func refreshClipboardSuggestion() {
        guard settings.clipboardSuggestion else {
            clipboardSuggestion = nil
            return
        }
        guard let raw = NSPasteboard.general.string(forType: .string)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              URLValidation.isValid(raw),
              raw != urlText else {
            clipboardSuggestion = nil
            return
        }
        clipboardSuggestion = raw
    }

    // MARK: - URL scheme

    /// Entry point for `penguin://download` links, called from the app delegate.
    /// Any local app can open this scheme, so a link normally only enqueues a
    /// job and shows the ordinary preview, which stays the consent gate. The
    /// one exception: a link with `auto=1` skips the preview when the person
    /// enabled auto-download for links in Settings (see `acceptSchemeRequest`).
    func handleURLScheme(_ raw: String) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let now = Date()

        recentSchemeInvocations.removeAll { now.timeIntervalSince($0) > Self.schemeBurstWindow }
        if recentSchemeInvocations.count >= Self.schemeBurstLimit {
            showIncomingLinkMessage(
                "Too many penguin:// links arrived at once. Wait a moment, then try again.",
                isError: true
            )
            return
        }
        if text == lastSchemeInvocation?.text,
           let last = lastSchemeInvocation?.date,
           now.timeIntervalSince(last) < Self.schemeRepeatWindow {
            return
        }
        recentSchemeInvocations.append(now)
        lastSchemeInvocation = (text, now)

        incomingLinkError = nil
        incomingLinkStatus = nil
        incomingLinkJobID = nil
        incomingLinkAutoStart = false

        switch URLSchemeRequest.parse(text) {
        case .failure(let failure):
            showIncomingLinkMessage(failure.message, isError: true)
        case .success(let request):
            acceptSchemeRequest(request)
        }
    }

    /// Drops the link-window state when that window closes, so a later snapshot
    /// cannot reopen a window the person already dismissed.
    func clearIncomingLink() {
        shouldShowIncomingLinkWindow = false
        incomingLinkJobID = nil
        incomingLinkError = nil
        incomingLinkStatus = nil
        incomingLinkAutoStart = false
    }

    private func acceptDeferredSchemeRequests() {
        guard isReady, !deferredSchemeRequests.isEmpty else { return }
        let requests = deferredSchemeRequests
        deferredSchemeRequests.removeAll()
        for request in requests {
            acceptSchemeRequest(request)
        }
    }

    private func acceptSchemeRequest(_ request: URLSchemeRequest) {
        guard isReady, let manager else {
            deferredSchemeRequests.append(request)
            return
        }

        // `auto=1` only counts when the person opted in in Settings. The
        // manager re-applies the same gate at enqueue; this local copy drives
        // the window, so a disallowed auto link is indistinguishable from a
        // plain link.
        let autoStart = request.autoStart && settings.allowURLSchemeAutoDownload

        if let existing = matchingJob(for: request) {
            incomingLinkJobID = existing.id
            incomingLinkAutoStart = autoStart
            incomingLinkError = nil
            if autoStart {
                incomingLinkStatus = nil
                if existing.state == .awaitingConfirmation && existing.pendingConfirmation == .preview {
                    // Already probed and parked at its preview: confirm it
                    // instead of showing the window. A job still probing is
                    // confirmed by reconcileIncomingLink when it parks; a job
                    // parked for a collection/duplicate/low-disk gate still
                    // opens the window below.
                    Task { await manager.confirmPreview(jobID: existing.id, clip: existing.clip) }
                } else if existing.state == .awaitingConfirmation {
                    presentIncomingLinkWindow()
                }
            } else {
                incomingLinkStatus = existing.state == .awaitingConfirmation
                    ? nil
                    : "That link is already in Penguin."
                presentIncomingLinkWindow()
            }
            return
        }

        incomingLinkJobID = nil
        incomingLinkAutoStart = autoStart
        incomingLinkError = nil
        incomingLinkStatus = nil
        if !autoStart {
            presentIncomingLinkWindow()
        }

        Task {
            do {
                let jobID = try await manager.enqueue(
                    url: request.urlString,
                    mode: request.mode,
                    preset: request.preset,
                    maxHeight: request.maxHeight,
                    audioFormat: request.audioFormat,
                    clip: request.clip,
                    autoStart: request.autoStart,
                    destinationFolder: request.destinationFolder
                )
                incomingLinkJobID = jobID
                snapshot = await manager.snapshot()
                reconcileIncomingLink()
            } catch let error as ManagerError {
                incomingLinkJobID = nil
                incomingLinkAutoStart = false
                incomingLinkError = error.message
                presentIncomingLinkWindow()
            } catch {
                incomingLinkJobID = nil
                incomingLinkAutoStart = false
                incomingLinkError = error.localizedDescription
                presentIncomingLinkWindow()
            }
        }
    }

    /// A link is only queued once while its job is still alive. A link whose
    /// job already finished is a new request, and the manager's own duplicate
    /// check still applies after probing.
    private func matchingJob(for request: URLSchemeRequest) -> Job? {
        jobs.first { request.matches(job: $0, settings: settings) }
    }

    /// The link window opens as soon as a link arrives and then follows that one
    /// job: it shows the preview once probing finishes, or the failure if the
    /// link cannot be prepared. A status message ("already in Penguin") speaks
    /// for itself and is not replaced by later snapshots. An auto-start job
    /// follows the same path silently: no window for the preview it skipped,
    /// but the window still appears for a gate it cannot skip or a failure.
    private func reconcileIncomingLink() {
        guard incomingLinkStatus == nil,
              let jobID = incomingLinkJobID,
              let job = snapshot.jobs.first(where: { $0.id == jobID }) else { return }

        if job.state == .awaitingConfirmation {
            if incomingLinkAutoStart, job.pendingConfirmation == .preview {
                // An auto repeat of a link whose job was queued without the
                // flag: confirm the parked preview instead of opening the
                // review window. The manager ignores this if the job has
                // already moved on.
                Task { await manager?.confirmPreview(jobID: job.id, clip: job.clip) }
                return
            }
            // Ordinary preview, or a gate auto-start never skips
            // (collection, duplicate, low disk): show the card for a decision.
            incomingLinkError = nil
            incomingLinkStatus = nil
            presentIncomingLinkWindow()
            return
        }

        if incomingLinkAutoStart {
            switch job.state {
            case .completed, .completedWithFailures, .cancelled:
                // Downloaded (or cancelled from the popover) with no window
                // ever shown; just stop tracking it.
                clearIncomingLink()
            case .failed, .interrupted:
                incomingLinkJobID = nil
                incomingLinkAutoStart = false
                incomingLinkStatus = nil
                incomingLinkError = job.error?.message ?? "That link didn’t reach the preview."
                presentIncomingLinkWindow()
            default:
                break // Probing/queued/downloading: still in flight, stay silent.
            }
            return
        }

        guard job.state.isTerminal else { return }

        incomingLinkJobID = nil
        incomingLinkStatus = nil
        incomingLinkError = job.error?.message ?? "That link didn’t reach the preview."
        presentIncomingLinkWindow()
    }

    private func showIncomingLinkMessage(_ message: String, isError: Bool) {
        incomingLinkJobID = nil
        incomingLinkAutoStart = false
        incomingLinkError = isError ? message : nil
        incomingLinkStatus = isError ? nil : message
        presentIncomingLinkWindow()
    }

    private func presentIncomingLinkWindow() {
        guard isReady else {
            shouldShowIncomingLinkWindow = true
            return
        }
        shouldShowIncomingLinkWindow = false
        URLSchemeWindowController.shared.show(state: self)
    }

    // MARK: - Job actions

    func confirmPending(collectionLimit: Int? = nil) {
        guard let job = pendingJob else { return }
        Task { await manager?.confirm(jobID: job.id, collectionLimit: collectionLimit) }
    }

    func confirmPreview(clip: ClipRange? = nil) {
        guard let job = pendingJob else { return }
        Task { await manager?.confirmPreview(jobID: job.id, clip: clip) }
    }

    func updatePending(
        mode: MediaMode? = nil,
        preset: VideoPreset? = nil,
        maxHeight: Int? = nil,
        audioFormat: AudioFormat? = nil
    ) {
        guard let job = pendingJob else { return }
        Task {
            await manager?.updateOptions(
                jobID: job.id,
                mode: mode,
                preset: preset,
                maxHeight: maxHeight,
                audioFormat: audioFormat
            )
        }
    }

    func cancel(_ job: Job) {
        Task {
            if job.kind == .collection {
                await manager?.cancelCollection(jobID: job.id)
            } else {
                await manager?.cancel(jobID: job.id)
            }
            refreshPartialDownloads()
        }
    }

    func remove(_ job: Job) {
        Task {
            await manager?.remove(jobID: job.id)
            refreshPartialDownloads()
        }
    }

    func retry(_ job: Job) {
        Task {
            await manager?.retry(jobID: job.id)
            refreshPartialDownloads()
        }
    }

    func clearFinished() {
        Task {
            await manager?.clearFinished()
            refreshPartialDownloads()
        }
    }

    func expandPlaylist(job: Job, limit: Int = 10) {
        Task { _ = await manager?.expandPlaylist(jobID: job.id, limit: limit) }
    }

    func clearHistory() {
        Task { await manager?.clearHistory() }
    }

    func removeHistory(_ entry: HistoryEntry) {
        Task { await manager?.removeHistory(id: entry.id) }
    }

    func probeResult(for jobID: UUID) async -> ProbeResult? {
        await manager?.probeResult(for: jobID)
    }

    func duplicateMatch(for jobID: UUID) -> HistoryEntry? {
        snapshot.duplicateMatches[jobID]
    }

    func diskCheck(for jobID: UUID) -> DiskSpaceCheck? {
        snapshot.diskChecks[jobID]
    }

    // MARK: - Settings

    func mutateSettings(_ mutation: (inout PenguinCore.Settings) -> Void) {
        var updated = snapshot.settings
        mutation(&updated)
        snapshot.settings = updated
        UpdateController.shared.setAutomaticChecks(updated.automaticUpdateChecks)
        UpdateController.shared.setAutomaticallyInstalls(updated.automaticallyInstallUpdates)
        Task { await manager?.setSettings(updated) }
    }

    func refreshPartialDownloads() {
        Task {
            partialDownloads = await manager?.partialDownloadSummary() ?? PartialDownloadSummary()
        }
    }

    /// Reconciles history with the destination folder. A file deleted in Finder
    /// disappears from Recent instead of blocking a later download.
    func refreshHistory() {
        Task { await manager?.pruneMissingHistory() }
    }

    func flushPartialDownloads() {
        guard let manager, !partialDownloads.isEmpty else { return }
        let summary = partialDownloads
        let bytes = ByteCountFormatter.string(fromByteCount: summary.bytes, countStyle: .file)
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Clear stored partial downloads?"
        alert.informativeText = "This removes \(summary.count) unfinished download\(summary.count == 1 ? "" : "s") (\(bytes)). Finished downloads are not affected, and a running download is left alone. Future retries will start from the beginning."
        alert.addButton(withTitle: "Clear Partial Downloads")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        isFlushingPartials = true
        Task {
            let removed = await manager.flushPartials()
            partialDownloads = await manager.partialDownloadSummary()
            isFlushingPartials = false
            showNotice(removed > 0
                ? "Cleared \(removed) stored partial download\(removed == 1 ? "" : "s")."
                : "There were no stored partial downloads to clear.")
        }
    }

    func chooseDestinationFolder() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose"
        panel.message = "Choose where Penguin saves downloads."
        if panel.runModal() == .OK, let url = panel.url {
            mutateSettings { $0.destinationFolder = url.path }
        }
    }

    func chooseCookieFile() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.plainText, .data]
        panel.prompt = "Use File"
        panel.message = "Choose a Netscape-format cookies file."
        if panel.runModal() == .OK, let url = panel.url {
            mutateSettings {
                $0.manualCookieFile = url.path
                $0.cookieMode = .manualFile
            }
        }
    }

    func setNotificationPreference(_ enabled: Bool) {
        mutateSettings { $0.notificationsEnabled = enabled }
        guard enabled else { return }
        Task {
            let granted = await NotificationService.shared.requestAuthorization()
            notificationsAuthorized = NotificationService.shared.isAuthorized
            notificationsDenied = NotificationService.shared.isDenied
            if !granted {
                notificationsAuthorized = false
                showNotice("Notifications aren’t allowed for Penguin. Downloads still work; status stays in the menu bar.")
            }
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        launchAtLoginError = nil
        Task {
            do {
                try LaunchAtLogin.set(enabled)
                mutateSettings { $0.launchAtLogin = enabled }
            } catch {
                launchAtLoginError = error.localizedDescription
                mutateSettings { $0.launchAtLogin = !enabled }
            }
        }
    }

    func refreshLaunchAtLogin() {
        let enabled = LaunchAtLogin.isEnabled
        if snapshot.settings.launchAtLogin != enabled {
            snapshot.settings.launchAtLogin = enabled
        }
    }

    func recheckTools() {
        Task { await manager?.refreshDependencies() }
    }

    func chooseTool(_ kind: ToolKind) {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.message = "Choose an Apple Silicon build of \(kind.title)."
        panel.prompt = "Use Executable"
        if panel.runModal() == .OK, let url = panel.url {
            mutateSettings { settings in
                switch kind {
                case .ytDlp: settings.toolOverrides.ytDlp = url.path
                case .ffmpeg: settings.toolOverrides.ffmpeg = url.path
                case .ffprobe: settings.toolOverrides.ffprobe = url.path
                case .jsRuntime: settings.toolOverrides.jsRuntime = url.path
                }
            }
            recheckTools()
        }
    }

    func resetTool(_ kind: ToolKind) {
        mutateSettings { settings in
            switch kind {
            case .ytDlp: settings.toolOverrides.ytDlp = nil
            case .ffmpeg: settings.toolOverrides.ffmpeg = nil
            case .ffprobe: settings.toolOverrides.ffprobe = nil
            case .jsRuntime: settings.toolOverrides.jsRuntime = nil
            }
        }
        recheckTools()
    }

    func loadYabSpaces() {
        Task { yabSpaces = await manager?.yabSpaces() ?? [] }
    }

    func checkYabAccess() {
        guard let manager else { return }
        yabAccessStatus = "Checking…"
        yabAccessFailed = false
        Task {
            let result = await manager.checkYabAccess()
            yabAccessStatus = result.message
            yabAccessFailed = !result.succeeded
        }
    }

    // MARK: - Files and diagnostics

    func reveal(_ job: Job) {
        if let path = job.outputPath {
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
        } else {
            NSWorkspace.shared.open(settings.destinationURL)
        }
    }

    func revealHistory(_ entry: HistoryEntry) {
        if let path = entry.outputPath, FileManager.default.fileExists(atPath: path) {
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
        } else {
            NSWorkspace.shared.open(settings.destinationURL)
        }
    }

    func openDestination() {
        NSWorkspace.shared.open(settings.destinationURL)
    }

    func exportDiagnostics() {
        NSApp.activate(ignoringOtherApps: true)
        let recorder = DiagnosticsRecorder(paths: .standard())
        let text = recorder.exportBundle(tools: dependencies, settings: settings)
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Penguin Diagnostics.txt"
        panel.allowedContentTypes = [.plainText]
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try Data(text.utf8).write(to: url)
            } catch {
                showNotice("The diagnostics file couldn’t be saved.")
            }
        }
    }

    func revealLogs() {
        NSWorkspace.shared.open(PenguinPaths.standard().logsDirectory)
    }

    func clearNotices() {
        notice = nil
        inlineError = nil
    }

    private func showNotice(_ message: String) {
        notice = message
        noticeTask?.cancel()
        noticeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            guard !Task.isCancelled else { return }
            if self?.notice == message {
                self?.notice = nil
            }
        }
    }

    // MARK: - Windows

    func showSettings() {
        SettingsWindowController.shared.show(state: self)
    }

    func showHistory() {
        HistoryWindowController.shared.show(state: self)
    }

    func checkForUpdates() {
        UpdateController.shared.checkForUpdates()
    }

    func openAvailableUpdate() {
        UpdateController.shared.openAvailableRelease()
    }

    func showThirdPartyNotices() {
        let bundled = Bundle.main.resourceURL?.appendingPathComponent("THIRD_PARTY_NOTICES.txt")
        let development = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Tools/manifest.json")
        if let bundled, FileManager.default.fileExists(atPath: bundled.path) {
            NSWorkspace.shared.open(bundled)
        } else if FileManager.default.fileExists(atPath: development.path) {
            showNotice("Third-party notices are generated into the app bundle by build.sh.")
        } else {
            showNotice("Third-party notices are not available in this build.")
        }
    }

    func showAbout() {
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "Penguin",
            .applicationVersion: AppInfo.version,
            .version: AppInfo.buildNumber,
            .credits: NSAttributedString(
                string: "A native menu-bar front end for yt-dlp.\nPenguin does not bypass DRM or access controls.",
                attributes: [.font: NSFont.systemFont(ofSize: 11)]
            )
        ])
        NSApp.activate(ignoringOtherApps: true)
    }

    func quit() {
        NSApp.terminate(nil)
    }
}

enum AppInfo {
    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.2.4"
    }

    static var buildNumber: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
    }
}

enum ToolsLocator {
    /// Resolution order: explicit environment override, the app bundle's
    /// Contents/Resources/Tools, then the repository Tools folder for
    /// `swift run`.
    static func resolve() -> URL {
        if let override = ProcessInfo.processInfo.environment["PENGUIN_TOOLS_DIR"], !override.isEmpty {
            return URL(fileURLWithPath: override, isDirectory: true)
        }
        let bundleHelpers = Bundle.main.bundleURL
            .appendingPathComponent("Contents/Resources/Tools", isDirectory: true)
        if FileManager.default.fileExists(atPath: bundleHelpers.path) {
            return bundleHelpers
        }
        let cwdTools = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
            .appendingPathComponent("Tools", isDirectory: true)
        if FileManager.default.fileExists(atPath: cwdTools.path) {
            return cwdTools
        }
        // .build/debug/Penguin → repository root
        let executable = URL(fileURLWithPath: CommandLine.arguments.first ?? "")
        let candidate = executable
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Tools", isDirectory: true)
        return FileManager.default.fileExists(atPath: candidate.path) ? candidate : cwdTools
    }
}

enum LaunchAtLogin {
    static var isEnabled: Bool {
        guard Bundle.main.bundleIdentifier != nil else { return false }
        return SMAppService.mainApp.status == .enabled
    }

    static func set(_ enabled: Bool) throws {
        guard Bundle.main.bundleIdentifier != nil else {
            throw NSError(domain: "Penguin", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Launch at login needs the packaged Penguin.app."
            ])
        }
        if enabled {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }
}
