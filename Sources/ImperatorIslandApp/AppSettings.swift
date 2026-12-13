import Foundation
import Observation

/// The settings the island reads. Stored in `UserDefaults` so every read sees the
/// same value. Which apps reach the island is not set here: macOS Settings decides
/// that under Notifications, and the island shows what the store holds.
@Observable
@MainActor
final class AppSettings {
    static let shared = AppSettings()

    enum Keys {
        static let displaySeconds = "displaySeconds"
    }

    static let allowedSeconds = 1...5

    static func clamp(_ seconds: Int) -> Int {
        min(allowedSeconds.upperBound, max(allowedSeconds.lowerBound, seconds))
    }

    /// How long the notification stays on screen before the island collapses.
    /// Clamped to `allowedSeconds`; macOS gives no such control, this app does.
    var displaySeconds: Int {
        get { seconds }
        set {
            let clamped = Self.clamp(newValue)
            seconds = clamped
            defaults.set(clamped, forKey: Keys.displaySeconds)
        }
    }

    private let defaults: UserDefaults
    private var seconds: Int

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let storedSeconds = defaults.object(forKey: Keys.displaySeconds) as? Int
        self.seconds = Self.clamp(storedSeconds ?? 3)
    }
}
