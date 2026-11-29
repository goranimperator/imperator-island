import AppKit

/// Bringing the user to the notification itself.
///
/// macOS gives a third party no way to select one delivered notification inside
/// another app: the store carries text and a bundle identifier, nothing that names
/// a row in Mail, Messages or Logic. So the click raises the app that sent it, with
/// its windows, which is the closest the platform allows. A running app is
/// activated; a closed one is launched.
@MainActor
enum NotificationOpener {
    static func open(bundleIdentifier: String) {
        guard !bundleIdentifier.isEmpty else { return }

        if let running = NSRunningApplication
            .runningApplications(withBundleIdentifier: bundleIdentifier)
            .first(where: { !$0.isTerminated }) {
            running.activate()
            return
        }

        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) else {
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        Task { try? await NSWorkspace.shared.openApplication(at: url, configuration: configuration) }
    }
}
