import AppKit
import IslandCore
import os

/// Bringing the user to the notification itself.
///
/// macOS gives a third party no way to select one delivered notification inside
/// another app: the store carries text and a bundle identifier, nothing that names
/// a row in Mail, Messages or Logic. So the click raises the app that sent it, with
/// its windows, which is the closest the platform allows.
///
/// The island is a non-activating panel of an accessory app, so this app is never the
/// active one when the click lands. `NSRunningApplication.activate()` is cooperative on
/// macOS 14 and later and does nothing for a caller that is not active, so both a running
/// and a closed app go through `NSWorkspace.openApplication`, which raises the app on
/// the caller's behalf.
@MainActor
enum NotificationOpener {
    private static let logger = Logger(subsystem: AppIdentity.bundleIdentifier, category: "open")

    static func open(bundleIdentifier: String) {
        guard !bundleIdentifier.isEmpty else { return }

        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) else {
            logger.info("no app found for \(bundleIdentifier, privacy: .public)")
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        Task {
            do {
                _ = try await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
                logger.info("opened \(bundleIdentifier, privacy: .public)")
            } catch {
                logger.error("open failed for \(bundleIdentifier, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
        }
    }
}
