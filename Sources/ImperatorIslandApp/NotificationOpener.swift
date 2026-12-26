import AppKit
import IslandCore
import os

/// Bringing the user to the notification itself.
///
/// Three ways, the best one first. A row can carry a link to the message, the mail or the
/// session, and the click opens it in the app that sent it (see `NotificationLink`). Else
/// the same notification is pressed in Notification Center, out of sight, which works for
/// every app but needs Accessibility (see `NotificationCenterPress`). Else the click raises
/// the app with its windows.
///
/// The island is a non-activating panel of an accessory app, so this app is never the
/// active one when the click lands. `NSRunningApplication.activate()` is cooperative on
/// macOS 14 and later and does nothing for a caller that is not active, so both a running
/// and a closed app go through `NSWorkspace.openApplication`, which raises the app on
/// the caller's behalf.
@MainActor
enum NotificationOpener {
    private static let logger = Logger(subsystem: AppIdentity.bundleIdentifier, category: "open")

    static func open(_ notification: IslandNotification, appName: String) {
        guard !notification.bundleIdentifier.isEmpty else { return }
        Task {
            if await openLink(of: notification) { return }
            if await pressInNotificationCenter(notification, appName: appName) { return }
            await raise(notification.bundleIdentifier)
        }
    }

    private static func openLink(of notification: IslandNotification) async -> Bool {
        let sender = notification.bundleIdentifier
        guard let link = notification.link,
              let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: sender) else { return false }
        do {
            // Named, so a link in a row can never reach another app than its sender.
            _ = try await NSWorkspace.shared.open([link], withApplicationAt: app, configuration: activating)
            logger.notice("opened \(sender, privacy: .private) at the notification, by link")
            return true
        } catch {
            logger.error("link failed for \(sender, privacy: .private): \(error.localizedDescription, privacy: .private)")
            return false
        }
    }

    private static func pressInNotificationCenter(_ notification: IslandNotification, appName: String) async -> Bool {
        let sender = notification.bundleIdentifier
        guard let id = notification.centerID else { return false }
        guard NotificationCenterPanel.isAllowed else {
            logger.notice("no exact click for \(sender, privacy: .private): Accessibility is off")
            return false
        }
        guard !NotificationCenterClearer.isRunning else {
            logger.notice("no exact click for \(sender, privacy: .private): Clear all is running")
            return false
        }
        switch await NotificationCenterPress.press(id, appName: appName, away: ScreenGeometry.pastEveryScreen) {
        case .pressed:
            logger.notice("opened \(sender, privacy: .private) at the notification, by Notification Center")
            return true
        case .missing:
            logger.notice("no exact click for \(sender, privacy: .private): not in Notification Center")
            return false
        case .unavailable(let reason):
            logger.error("no exact click for \(sender, privacy: .private): \(reason, privacy: .public)")
            return false
        }
    }

    private static func raise(_ sender: String) async {
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: sender) else {
            logger.notice("no app found for \(sender, privacy: .private)")
            return
        }
        do {
            _ = try await NSWorkspace.shared.openApplication(at: app, configuration: activating)
            logger.notice("opened \(sender, privacy: .private)")
        } catch {
            logger.error("open failed for \(sender, privacy: .private): \(error.localizedDescription, privacy: .private)")
        }
    }

    private static var activating: NSWorkspace.OpenConfiguration {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        return configuration
    }
}
