import AppKit
import IslandCore

/// Full Disk Access is what macOS requires before any app may read the notification
/// store. There is no way to trigger the prompt from code: the app detects the
/// denial, sends the user to Privacy & Security, and offers a re-check for afterwards.
enum FullDiskAccess {
    static var notificationSettingsURL: URL? {
        URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")
    }

    /// macOS 27.3 no longer opens the Full Disk Access page from a link. This one stops a
    /// click short: Privacy & Security, scrolled to the Full Disk Access row.
    static var privacySettingsURL: URL? {
        URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_AllFiles")
    }

    static func openPrivacySettings() {
        guard let url = privacySettingsURL else { return }
        NSWorkspace.shared.open(url)
    }

    static func openNotificationSettings() {
        guard let url = notificationSettingsURL else { return }
        NSWorkspace.shared.open(url)
    }
}
