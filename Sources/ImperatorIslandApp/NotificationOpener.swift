import AppKit
import IslandCore
import os

/// Bringing the user to the notification itself.
///
/// When the row carries a link to the message, the mail or the session, the click opens it
/// in the app that sent it (see `NotificationLink`). Other rows hold only text and a bundle
/// identifier, and then the click raises the app with its windows.
///
/// The island is a non-activating panel of an accessory app, so this app is never the
/// active one when the click lands. `NSRunningApplication.activate()` is cooperative on
/// macOS 14 and later and does nothing for a caller that is not active, so both a running
/// and a closed app go through `NSWorkspace.openApplication`, which raises the app on
/// the caller's behalf.
@MainActor
enum NotificationOpener {
    private static let logger = Logger(subsystem: AppIdentity.bundleIdentifier, category: "open")

    static func open(bundleIdentifier: String, link: URL?) {
        guard !bundleIdentifier.isEmpty else { return }

        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) else {
            logger.info("no app found for \(bundleIdentifier, privacy: .public)")
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        Task {
            if let link {
                do {
                    // Named, so a link in a row can never reach another app than its sender.
                    _ = try await NSWorkspace.shared.open([link], withApplicationAt: app, configuration: configuration)
                    logger.info("opened \(bundleIdentifier, privacy: .public) at the notification")
                    return
                } catch {
                    logger.error("link failed for \(bundleIdentifier, privacy: .public): \(error.localizedDescription, privacy: .private)")
                }
            }
            do {
                _ = try await NSWorkspace.shared.openApplication(at: app, configuration: configuration)
                logger.info("opened \(bundleIdentifier, privacy: .public)")
            } catch {
                logger.error("open failed for \(bundleIdentifier, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
        }
    }
}
