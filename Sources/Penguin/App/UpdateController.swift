import AppKit
import Foundation
import Observation
import PenguinCore
@preconcurrency import Sparkle

/// Update checks. Sparkle is used when a signed appcast is configured. Without
/// one, Penguin compares its version with the latest public GitHub release, so
/// "Check Now" still works for the unsigned builds published on GitHub.
@MainActor
@Observable
final class UpdateController: NSObject {
    static let shared = UpdateController()

    /// Sparkle has a feed URL and public key.
    private(set) var isConfigured = false
    /// A GitHub release check is in flight.
    private(set) var isChecking = false
    private(set) var statusMessage: String?
    private(set) var updateAvailable: String?
    private(set) var releasePageURL: URL?
    private(set) var downloadURL: URL?
    /// `owner/name` for the public repository that publishes releases.
    private(set) var githubRepository: String?

    @ObservationIgnored private var controller: SPUStandardUpdaterController?
    @ObservationIgnored private var postponedInstall: InstallBox?
    @ObservationIgnored private var hasActiveWork: @MainActor () -> Bool = { false }
    @ObservationIgnored private var notifyUpdates: @MainActor () -> Bool = { false }
    @ObservationIgnored private var automaticChecksEnabled = false
    @ObservationIgnored private var automaticallyInstallsUpdates = false
    @ObservationIgnored private var periodicCheckTask: Task<Void, Never>?

    /// GitHub's API is cheap, but once a day is plenty for release checks.
    private static let checkInterval: Duration = .seconds(24 * 60 * 60)
    private static let notifiedVersionKey = "PenguinNotifiedUpdateVersion"

    private override init() { super.init() }

    func configure(
        automaticChecks: Bool,
        automaticallyInstalls: Bool,
        hasActiveWork: @escaping @MainActor () -> Bool,
        notifyUpdates: @escaping @MainActor () -> Bool
    ) {
        self.hasActiveWork = hasActiveWork
        self.notifyUpdates = notifyUpdates
        automaticChecksEnabled = automaticChecks
        automaticallyInstallsUpdates = automaticallyInstalls
        githubRepository = Self.configuredRepository()

        let feed = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String ?? ""
        let key = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String ?? ""
        guard !feed.isEmpty, !key.isEmpty, !feed.contains("__") else {
            isConfigured = false
            if automaticChecks {
                startPeriodicChecks()
                Task { await checkGitHub(interactive: false) }
            }
            return
        }

        let updaterController = SPUStandardUpdaterController(
            startingUpdater: false,
            updaterDelegate: self,
            userDriverDelegate: nil
        )
        controller = updaterController
        isConfigured = true
        updaterController.updater.automaticallyChecksForUpdates = automaticChecks
        updaterController.updater.automaticallyDownloadsUpdates = automaticallyInstalls
        do {
            try updaterController.updater.start()
        } catch {
            controller = nil
            isConfigured = false
            statusMessage = "The updater could not start: \(error.localizedDescription)"
        }
    }

    func setAutomaticChecks(_ enabled: Bool) {
        let wasEnabled = automaticChecksEnabled
        automaticChecksEnabled = enabled
        controller?.updater.automaticallyChecksForUpdates = enabled

        guard !isConfigured else { return }
        if enabled {
            startPeriodicChecks()
            if !wasEnabled, !isChecking {
                Task { await checkGitHub(interactive: false) }
            }
        } else {
            stopPeriodicChecks()
        }
    }

    /// Downloads an available update in the background and installs it on quit.
    /// Sparkle still postpones the install while a download is active.
    func setAutomaticallyInstalls(_ enabled: Bool) {
        automaticallyInstallsUpdates = enabled
        controller?.updater.automaticallyDownloadsUpdates = enabled
    }

    func checkForUpdates() {
        if let controller {
            statusMessage = nil
            controller.checkForUpdates(nil)
            return
        }
        Task { await checkGitHub(interactive: true) }
    }

    /// Opens the release page, or the attached disk image if there is one.
    func openAvailableRelease() {
        guard let url = downloadURL ?? releasePageURL else { return }
        NSWorkspace.shared.open(url)
    }

    /// Called whenever the manager's active-work state changes. If an update
    /// finished downloading while a job was running, install it once the queue
    /// goes quiet.
    func activeWorkChanged(_ active: Bool) {
        guard !active, let box = postponedInstall else { return }
        postponedInstall = nil
        box.install()
    }

    // MARK: - GitHub releases

    private func checkGitHub(interactive: Bool) async {
        guard !isChecking else { return }
        guard let repository = githubRepository else {
            statusMessage = "This build has no GitHub repository configured for update checks."
            return
        }

        isChecking = true
        statusMessage = "Checking GitHub releases…"
        defer { isChecking = false }

        let client = GitHubReleaseClient(repository: repository)
        do {
            let release = try await client.latestRelease(userAgent: "Penguin/\(currentVersion)")
            guard !release.isDraft, !release.isPrerelease else {
                clearAvailableUpdate()
                statusMessage = "Penguin is up to date."
                return
            }

            if ReleaseVersion.isNewer(release.version, than: currentVersion) {
                updateAvailable = release.version
                releasePageURL = release.htmlURL
                downloadURL = release.diskImage?.browserDownloadURL ?? release.htmlURL
                statusMessage = "Penguin \(release.version) is available."
                if interactive {
                    presentUpdateAlert(version: release.version)
                } else {
                    announceUpdate(version: release.version)
                }
            } else {
                clearAvailableUpdate()
                statusMessage = "Penguin is up to date. Latest release: \(release.version)."
            }
        } catch is CancellationError {
            statusMessage = nil
        } catch {
            // Keep any update already found; a transient network failure should
            // not make the menu-bar indicator disappear.
            statusMessage = "Update check failed: \(error.localizedDescription)"
        }
    }

    private func clearAvailableUpdate() {
        updateAvailable = nil
        releasePageURL = nil
        downloadURL = nil
    }

    /// Background checks get one notification per version. Manual checks show
    /// an alert instead, and the menu-bar icon is always updated.
    private func announceUpdate(version: String) {
        guard notifyUpdates(), NotificationService.shared.isAuthorized else { return }
        let defaults = UserDefaults.standard
        guard defaults.string(forKey: Self.notifiedVersionKey) != version else { return }
        defaults.set(version, forKey: Self.notifiedVersionKey)
        NotificationService.shared.notify(
            title: "Penguin \(version) is available",
            body: "Open Penguin and choose Download Penguin \(version) to get the update."
        )
    }

    private func startPeriodicChecks() {
        periodicCheckTask?.cancel()
        guard !isConfigured, githubRepository != nil else { return }
        periodicCheckTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.checkInterval)
                guard !Task.isCancelled, let self else { return }
                await self.checkGitHub(interactive: false)
            }
        }
    }

    private func stopPeriodicChecks() {
        periodicCheckTask?.cancel()
        periodicCheckTask = nil
    }

    private func presentUpdateAlert(version: String) {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "Penguin \(version) is available"
        alert.informativeText = "Download the new version from GitHub, quit Penguin, and replace it in Applications."
        alert.addButton(withTitle: "View Release")
        alert.addButton(withTitle: "Later")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            openAvailableRelease()
        }
    }

    private var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    private static func configuredRepository() -> String? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "PenguinGitHubRepository") as? String else {
            return nil
        }
        let repository = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !repository.isEmpty, !repository.contains("__") else { return nil }
        return repository
    }
}

/// Sparkle calls its delegate on the main thread, but the install block is not
/// `Sendable`. The box keeps the compiler honest without changing that contract.
@MainActor
private final class InstallBox {
    let install: () -> Void

    init(_ install: @escaping () -> Void) {
        self.install = install
    }
}

// MARK: - SPUUpdaterDelegate

extension UpdateController: SPUUpdaterDelegate {
    nonisolated func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        let version = item.displayVersionString
        Task { @MainActor in
            self.updateAvailable = version
            self.statusMessage = "Penguin \(version) is available."
        }
    }

    nonisolated func updater(
        _ updater: SPUUpdater,
        shouldPostponeRelaunchForUpdate item: SUAppcastItem,
        untilInvokingBlock installHandler: @escaping () -> Void
    ) -> Bool {
        // Sparkle invokes delegates on the main thread. The block is imported
        // without `@Sendable`, so state that contract explicitly before it
        // crosses into the main actor.
        let handler = unsafeBitCast(installHandler, to: (@Sendable () -> Void).self)
        return MainActor.assumeIsolated {
            guard hasActiveWork() else { return false }
            postponedInstall = InstallBox { handler() }
            statusMessage = "Penguin \(item.displayVersionString) will install when the current download finishes."
            return true
        }
    }

    nonisolated func updater(
        _ updater: SPUUpdater,
        didFinishUpdateCycleFor updateCheck: SPUUpdateCheck,
        error: (any Error)?
    ) {
        Task { @MainActor in
            if let error {
                self.statusMessage = "Update check failed: \(error.localizedDescription)"
            } else if self.updateAvailable == nil {
                self.statusMessage = "Penguin is up to date."
            }
        }
    }
}
