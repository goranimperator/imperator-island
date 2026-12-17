import AppKit

/// Whether anybody can see the screen. False while it is locked, while the displays sleep
/// and while another user has the Mac, so a banner is not spent on an empty chair.
///
/// macOS has no public notification for the lock. `com.apple.screenIsLocked` and its
/// counterpart are what the login window posts, and have been for many releases. If they
/// ever stop, banners are shown behind the lock again and nothing else breaks.
@MainActor
final class ScreenPresence {
    private var locked = ScreenPresence.isLockedNow
    private var displaysAsleep = false
    private var sessionInactive = false
    private var reported = true
    private let onChange: (Bool) -> Void

    private static var isLockedNow: Bool {
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        return session?["CGSSessionScreenIsLocked"] as? Bool ?? false
    }

    /// Lives as long as the app, so the observers are never removed. `onChange` is called
    /// with true when the screen can be seen again.
    init(onChange: @escaping (Bool) -> Void) {
        self.onChange = onChange
        let system = DistributedNotificationCenter.default()
        observe(system, "com.apple.screenIsLocked") { $0.locked = true }
        observe(system, "com.apple.screenIsUnlocked") { $0.locked = false }
        let workspace = NSWorkspace.shared.notificationCenter
        observe(workspace, NSWorkspace.screensDidSleepNotification.rawValue) { $0.displaysAsleep = true }
        observe(workspace, NSWorkspace.screensDidWakeNotification.rawValue) {
            $0.displaysAsleep = false
            // The unlock may have come and gone while the Mac was asleep.
            $0.locked = Self.isLockedNow
        }
        observe(workspace, NSWorkspace.sessionDidResignActiveNotification.rawValue) { $0.sessionInactive = true }
        observe(workspace, NSWorkspace.sessionDidBecomeActiveNotification.rawValue) { $0.sessionInactive = false }
        report()
    }

    private func observe(_ center: NotificationCenter, _ name: String, _ update: @escaping @MainActor (ScreenPresence) -> Void) {
        center.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                update(self)
                self.report()
            }
        }
    }

    private func report() {
        let visible = !locked && !displaysAsleep && !sessionInactive
        guard visible != reported else { return }
        reported = visible
        onChange(visible)
    }
}
