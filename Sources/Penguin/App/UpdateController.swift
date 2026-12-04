import Foundation
import Observation
@preconcurrency import Sparkle

/// Thin wrapper around Sparkle. Development builds have no feed URL or public
/// key in Info.plist, so updates stay dormant rather than presenting a broken
/// "Check Now" button.
@MainActor
@Observable
final class UpdateController: NSObject {
    static let shared = UpdateController()

    private(set) var isConfigured = false
    private(set) var statusMessage: String?
    private(set) var updateAvailable: String?

    @ObservationIgnored private var controller: SPUStandardUpdaterController?
    @ObservationIgnored private var postponedInstall: InstallBox?
    @ObservationIgnored private var hasActiveWork: @MainActor () -> Bool = { false }

    private override init() { super.init() }

    func configure(automaticChecks: Bool, hasActiveWork: @escaping @MainActor () -> Bool) {
        self.hasActiveWork = hasActiveWork

        let feed = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String ?? ""
        let key = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String ?? ""
        guard !feed.isEmpty, !key.isEmpty, !feed.contains("__") else {
            isConfigured = false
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
        do {
            try updaterController.updater.start()
        } catch {
            controller = nil
            isConfigured = false
            statusMessage = "The updater could not start: \(error.localizedDescription)"
        }
    }

    func setAutomaticChecks(_ enabled: Bool) {
        controller?.updater.automaticallyChecksForUpdates = enabled
    }

    func checkForUpdates() {
        guard let controller else {
            statusMessage = "This development build has no update feed. Set SPARKLE_FEED_URL and SPARKLE_PUBLIC_ED_KEY when building a release."
            return
        }
        statusMessage = nil
        controller.checkForUpdates(nil)
    }

    /// Called whenever the manager's active-work state changes. If an update
    /// finished downloading while a job was running, install it once the queue
    /// goes quiet.
    func activeWorkChanged(_ active: Bool) {
        guard !active, let box = postponedInstall else { return }
        postponedInstall = nil
        box.install()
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
