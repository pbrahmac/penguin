import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Posted by a second copy of Penguin that received a `penguin://` link while
    /// another copy already owns the queue. LaunchServices normally hands the
    /// link to the running app directly; this covers two copies of the bundle.
    private static let forwardedURLNotification = Notification.Name("com.penguin.Penguin.forwardedURL")

    private var existingInstance: NSRunningApplication?
    private var forwardedLink = false

    func applicationWillFinishLaunching(_ notification: Notification) {
        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(receiveForwardedURL(_:)),
            name: Self.forwardedURLNotification,
            object: nil,
            suspensionBehavior: .deliverImmediately
        )

        // Single instance: activate the copy that is already running. Hold off
        // terminating until `application(_:open:)` has had a chance to run, so a
        // link that launched this copy is forwarded instead of dropped.
        guard let bundleIdentifier = Bundle.main.bundleIdentifier else { return }
        existingInstance = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier)
            .first { $0 != NSRunningApplication.current }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        let links = urls.filter { $0.scheme?.lowercased() == "penguin" }
        guard !links.isEmpty else { return }

        guard let existingInstance else {
            for link in links {
                AppState.shared.handleURLScheme(link.absoluteString)
            }
            return
        }

        // This copy is about to quit; the running copy must finish the job.
        forwardedLink = true
        for link in links {
            DistributedNotificationCenter.default().postNotificationName(
                Self.forwardedURLNotification,
                object: link.absoluteString,
                userInfo: nil,
                deliverImmediately: true
            )
        }
        existingInstance.activate()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            NSApp.terminate(nil)
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        guard let existingInstance, !forwardedLink else { return }
        existingInstance.activate()
        NSApp.terminate(nil)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // A copy that lost the single-instance race must not open the queue.
        if existingInstance != nil { return .terminateNow }
        guard AppState.shared.hasActiveWork else { return .terminateNow }

        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Quit Penguin?"
        alert.informativeText = "A download is in progress. Quitting stops it, and it can be retried next time Penguin opens."
        alert.addButton(withTitle: "Quit")
        alert.addButton(withTitle: "Keep Downloading")
        return alert.runModal() == .alertFirstButtonReturn ? .terminateNow : .terminateCancel
    }

    @objc private func receiveForwardedURL(_ notification: Notification) {
        guard let raw = notification.object as? String else { return }
        Task { @MainActor in
            AppState.shared.handleURLScheme(raw)
        }
    }
}
