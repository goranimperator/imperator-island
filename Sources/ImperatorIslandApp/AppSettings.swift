import AppKit
import Foundation
import Observation

/// The settings the island and the app list read. Stored in `UserDefaults` so the
/// scanner and the views always see the same values.
@Observable
@MainActor
final class AppSettings {
    static let shared = AppSettings()

    enum Keys {
        static let displaySeconds = "displaySeconds"
        static let hiddenBundleIDs = "hiddenBundleIDs"
        static let scanExternalDrives = "scanExternalDrives"
    }

    static let allowedSeconds = 1...5

    /// How long the notification stays on screen before the island collapses.
    /// Clamped to `allowedSeconds`; macOS gives no such control, this app does.
    var displaySeconds: Int {
        get { seconds }
        set {
            let clamped = min(Self.allowedSeconds.upperBound, max(Self.allowedSeconds.lowerBound, newValue))
            seconds = clamped
            defaults.set(clamped, forKey: Keys.displaySeconds)
        }
    }

    /// Apps the user switched off. Everything else is shown, so a freshly
    /// installed app needs no setup before its notifications reach the island.
    var hiddenBundleIDs: Set<String> {
        get { hidden }
        set {
            hidden = newValue
            defaults.set(Array(newValue).sorted(), forKey: Keys.hiddenBundleIDs)
        }
    }

    var scanExternalDrives: Bool {
        get { scansExternalDrives }
        set {
            scansExternalDrives = newValue
            defaults.set(newValue, forKey: Keys.scanExternalDrives)
        }
    }

    private let defaults: UserDefaults
    private var seconds: Int
    private var hidden: Set<String>
    private var scansExternalDrives: Bool

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let storedSeconds = defaults.object(forKey: Keys.displaySeconds) as? Int
        self.seconds = min(Self.allowedSeconds.upperBound, max(Self.allowedSeconds.lowerBound, storedSeconds ?? 3))
        self.hidden = Set(defaults.stringArray(forKey: Keys.hiddenBundleIDs) ?? [])
        self.scansExternalDrives = defaults.object(forKey: Keys.scanExternalDrives) as? Bool ?? true
    }

    func isEnabled(_ bundleIdentifier: String) -> Bool {
        !hidden.contains(bundleIdentifier)
    }

    func setEnabled(_ enabled: Bool, bundleIdentifier: String) {
        if enabled {
            hidden.remove(bundleIdentifier)
        } else {
            hidden.insert(bundleIdentifier)
        }
        defaults.set(Array(hidden).sorted(), forKey: Keys.hiddenBundleIDs)
    }
}
