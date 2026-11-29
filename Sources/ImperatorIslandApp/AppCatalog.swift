import AppKit
import Foundation

/// One row in the app list: an installed bundle, or a bundle identifier that posted
/// a notification without being found on disk (a web app, for instance).
@MainActor
struct InstalledApplication: Identifiable {
    let id: String
    let url: URL?
    let bundleIdentifier: String?
    let name: String
    let icon: NSImage

    init(url: URL) {
        self.id = url.path
        self.url = url
        self.bundleIdentifier = AppIcons.bundle(forApplicationAt: url)?.bundleIdentifier
        self.name = AppIcons.name(forApplicationAt: url)
        self.icon = AppIcons.image(forApplicationAt: url)
    }

    init(bundleIdentifier: String) {
        self.id = bundleIdentifier
        self.url = nil
        self.bundleIdentifier = bundleIdentifier
        self.name = AppIcons.name(for: bundleIdentifier)
        self.icon = AppIcons.image(for: bundleIdentifier)
    }
}

@MainActor
enum AppCatalog {
    /// Scans off the main thread, then builds the rows on the main actor because
    /// icons and bundle names are AppKit work.
    static func load(scanExternalDrives: Bool) async -> [InstalledApplication] {
        let urls = await Task.detached(priority: .userInitiated) {
            AppDiscovery.installedApps(scanExternalDrives: scanExternalDrives)
        }.value
        return urls.map(InstalledApplication.init(url:))
    }
}
