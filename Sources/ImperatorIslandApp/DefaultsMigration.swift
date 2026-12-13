import Foundation
import IslandCore

/// The app was first built as `com.goran.ImperatorIsland` and now follows the Imperator
/// naming, `com.goranimperator.ImperatorIsland`. A new identifier is a new, empty
/// defaults domain, so the two settings that matter are copied over once: how long the
/// island stays up, and where the reader stopped, so a restart does not replay or skip.
enum DefaultsMigration {
    private static let previousDomain = "com.goran.ImperatorIsland"
    private static let doneKey = "migratedFromPreviousBundleID"
    private static let keys = ["displaySeconds", "lastSeenRecordID"]

    static func run() {
        guard let previous = UserDefaults(suiteName: previousDomain) else { return }
        SettingsMigration.run(from: previous, to: .standard, keys: keys, doneKey: doneKey)
    }
}
