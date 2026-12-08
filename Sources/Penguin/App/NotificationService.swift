import Foundation
import UserNotifications

/// Thin wrapper around UserNotifications. When Penguin runs as a bare SwiftPM
/// executable there is no bundle identifier and the notification center is
/// unavailable, so all calls become honest no-ops.
@MainActor
final class NotificationService: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationService()

    nonisolated static let completedCategory = "penguin.download.completed"
    nonisolated static let failedCategory = "penguin.download.failed"
    nonisolated static let showAction = "penguin.show"
    nonisolated static let openAction = "penguin.open"
    nonisolated static let retryAction = "penguin.retry"
    nonisolated static let jobIDKey = "jobID"
    nonisolated static let pathKey = "path"

    private(set) var isAuthorized = false
    private(set) var isDenied = false

    private var isAvailable: Bool {
        Bundle.main.bundleIdentifier != nil && Bundle.main.bundlePath.hasSuffix(".app")
    }

    private override init() {
        super.init()
        guard isAvailable else { return }
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        let show = UNNotificationAction(identifier: Self.showAction, title: "Show in Finder")
        let open = UNNotificationAction(identifier: Self.openAction, title: "Open")
        let retry = UNNotificationAction(identifier: Self.retryAction, title: "Retry")
        center.setNotificationCategories([
            UNNotificationCategory(
                identifier: Self.completedCategory,
                actions: [show, open],
                intentIdentifiers: []
            ),
            UNNotificationCategory(
                identifier: Self.failedCategory,
                actions: [retry, show],
                intentIdentifiers: []
            ),
        ])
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

    func notify(
        title: String,
        body: String,
        category: String? = nil,
        jobID: UUID? = nil,
        path: String? = nil
    ) {
        guard isAvailable, isAuthorized else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        if let category {
            content.categoryIdentifier = category
        }
        var info: [String: String] = [:]
        if let jobID { info[Self.jobIDKey] = jobID.uuidString }
        if let path { info[Self.pathKey] = path }
        content.userInfo = info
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

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let info = response.notification.request.content.userInfo
        let jobID = (info[Self.jobIDKey] as? String).flatMap(UUID.init(uuidString:))
        let path = info[Self.pathKey] as? String
        let action = response.actionIdentifier
        Task { @MainActor in
            AppState.shared.handleNotificationAction(action, jobID: jobID, path: path)
        }
        completionHandler()
    }
}
