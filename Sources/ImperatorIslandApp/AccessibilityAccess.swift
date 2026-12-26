import ApplicationServices
import Observation

/// Accessibility is what macOS asks for before one app may press a button in another. The
/// island needs it to press a notification and the Clear All button in Notification Center,
/// and for nothing else. Without it a click still opens the sending app, and Clear all
/// restarts Notification Center.
@Observable
@MainActor
final class AccessibilityAccess {
    static let shared = AccessibilityAccess()

    private(set) var isAllowed = NotificationCenterPanel.isAllowed
    @ObservationIgnored private var token: NSObjectProtocol?

    /// macOS posts this when any app gains or loses Accessibility, a moment before the new
    /// answer can be read.
    func start() {
        guard token == nil else { return }
        token = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.accessibility.api"), object: nil, queue: .main
        ) { _ in
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(500))
                AccessibilityAccess.shared.check()
            }
        }
    }

    func check() {
        let allowed = NotificationCenterPanel.isAllowed
        if isAllowed != allowed { isAllowed = allowed }
    }

    /// Asking puts the app in the list, where it only has to be switched on.
    func request() {
        // The value of `kAXTrustedCheckOptionPrompt`, a global that Swift 6 does not let in.
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        SystemSettings.open(.accessibility)
    }
}
