import AppKit
import SwiftUI

@main
struct PenguinApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var state = AppState.shared

    var body: some Scene {
        MenuBarExtra {
            PopoverView()
                .environment(state)
        } label: {
            Image(systemName: state.menuBarSymbol)
                .accessibilityLabel(state.menuBarAccessibilityLabel)
        }
        .menuBarExtraStyle(.window)
    }
}
