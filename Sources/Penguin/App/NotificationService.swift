import Foundation
import UserNotifications

/// Thin wrapper around UserNotifications. When Penguin runs as a bare SwiftPM
/// executable there is no bundle identifier and the notification center is
/// unavailable, so all calls become honest no-ops.
@MainActor
final class NotificationService: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationService()

    private(set) var isAuthorized = false
    private(set) var isDenied = false

    private var isAvailable: Bool {
        Bundle.main.bundleIdentifier != nil && Bundle.main.bundlePath.hasSuffix(".app")
    }

    private override init() {
        super.init()
        guard isAvailable else { return }
        UNUserNotificationCenter.current().delegate = self
    }

    func refreshAuthorization() async {
        guard isAvailable else {
            isAuthorized = false
            isDenied = false
            return
        }
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            isAuthorized = true
            isDenied = false
        case .denied:
            isAuthorized = false
            isDenied = true
        case .notDetermined:
            isAuthorized = false
            isDenied = false
        @unknown default:
            isAuthorized = false
            isDenied = false
        }
    }

    @discardableResult
    func requestAuthorization() async -> Bool {
        guard isAvailable else { return false }
        do {
            let granted = try await UNUserNotificationCenter.current()
                .requestAuthorization(options: [.alert, .sound])
            await refreshAuthorization()
            return granted && isAuthorized
        } catch {
            await refreshAuthorization()
            return false
        }
    }

    func notify(title: String, body: String) {
        guard isAvailable, isAuthorized else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(
            identifier: UUID().uuidString,
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }
}
