import Foundation

/// Holds a ProcessInfo activity assertion while work is active so App Nap or
/// idle sleep cannot throttle a download.
public final class SleepAssertion: @unchecked Sendable {
    private let lock = NSLock()
    private var token: NSObjectProtocol?

    public init() {}

    public func begin(reason: String = "Penguin is downloading media") {
        lock.lock()
        defer { lock.unlock() }
        guard token == nil else { return }
        token = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .idleSystemSleepDisabled, .automaticTerminationDisabled],
            reason: reason
        )
    }

    public func end() {
        lock.lock()
        defer { lock.unlock() }
        guard let token else { return }
        ProcessInfo.processInfo.endActivity(token)
        self.token = nil
    }

    deinit {
        if let token {
            ProcessInfo.processInfo.endActivity(token)
        }
    }
}
