import AppKit

/// The System Settings panes this app sends the user to, and the one way of opening them.
enum SystemSettings {
    enum Pane: String {
        case notifications = "com.apple.Notifications-Settings.extension"
        /// What macOS requires before any app may read the notification store. No code can
        /// trigger a prompt for it, so the app sends the user here and checks again afterwards.
        /// macOS 27.3 no longer opens the Full Disk Access page from a link. This one stops
        /// a click short: Privacy & Security, scrolled to the Full Disk Access row.
        case fullDiskAccess = "com.apple.settings.PrivacySecurity.extension?Privacy_AllFiles"
        case accessibility = "com.apple.preference.security?Privacy_Accessibility"

        var url: URL? { URL(string: "x-apple.systempreferences:\(rawValue)") }
    }

    static func open(_ pane: Pane) {
        guard let url = pane.url else { return }
        NSWorkspace.shared.open(url)
    }
}
