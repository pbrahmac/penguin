import AppKit
import SwiftUI

@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    static let shared = SettingsWindowController()
    private var window: NSWindow?

    var isVisible: Bool { window?.isVisible == true }

    func show(state: AppState) {
        if window == nil {
            let hosting = NSHostingController(rootView: SettingsView().environment(state))
            let window = NSWindow(contentViewController: hosting)
            window.title = "Penguin Settings"
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.setContentSize(NSSize(width: 680, height: 590))
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            window.setFrameAutosaveName("PenguinSettingsWindow")
            self.window = window
        }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    nonisolated func windowWillClose(_ notification: Notification) {
        MainActor.assumeIsolated {
            WindowPolicy.restoreAccessoryIfNeeded()
        }
    }
}

@MainActor
final class HistoryWindowController: NSObject, NSWindowDelegate {
    static let shared = HistoryWindowController()
    private var window: NSWindow?

    var isVisible: Bool { window?.isVisible == true }

    func show(state: AppState) {
        if window == nil {
            let hosting = NSHostingController(rootView: HistoryView().environment(state))
            let window = NSWindow(contentViewController: hosting)
            window.title = "Penguin History"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.setContentSize(NSSize(width: 560, height: 520))
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            window.setFrameAutosaveName("PenguinHistoryWindow")
            self.window = window
        }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    nonisolated func windowWillClose(_ notification: Notification) {
        MainActor.assumeIsolated {
            WindowPolicy.restoreAccessoryIfNeeded()
        }
    }
}

@MainActor
enum WindowPolicy {
    static func restoreAccessoryIfNeeded() {
        let hasVisibleWindow = SettingsWindowController.shared.isVisible || HistoryWindowController.shared.isVisible
        if !hasVisibleWindow {
            NSApp.setActivationPolicy(.accessory)
        }
    }
}
