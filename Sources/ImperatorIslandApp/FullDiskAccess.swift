import AppKit
import IslandCore

/// Full Disk Access is what macOS requires before any app may read the notification
/// store. There is no way to trigger the prompt from code: the app detects the
/// denial, sends the user to Privacy & Security, and offers a re-check for afterwards.
enum FullDiskAccess {
    static func openPrivacySettings() {
        SystemSettings.open(.fullDiskAccess)
    }

    static func openNotificationSettings() {
        SystemSettings.open(.notifications)
    }
}
