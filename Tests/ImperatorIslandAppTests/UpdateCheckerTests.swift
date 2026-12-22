import Foundation
import IslandCore
import Testing

@testable import ImperatorIslandApp

/// Settings in memory: a suite of its own leaves a file in Preferences after every run.
private nonisolated final class MemoryDefaults: UserDefaults, @unchecked Sendable {
    private var values: [String: Any]

    init(_ values: [String: Any]) {
        self.values = values
        super.init(suiteName: nil)!
    }

    override func object(forKey key: String) -> Any? { values[key] }
    override func set(_ value: Any?, forKey key: String) { values[key] = value }
    override func double(forKey key: String) -> Double { values[key] as? Double ?? 0 }
    override func string(forKey key: String) -> String? { values[key] as? String }
}

@Suite("Update check")
struct UpdateCheckerTests {
    private static let day: TimeInterval = 24 * 60 * 60

    private func isDue(after seconds: TimeInterval, enabled: Bool = true) -> Bool {
        UpdateChecker(defaults: MemoryDefaults([
            UpdateChecker.lastCheckKey: Date.now.timeIntervalSince1970 - seconds,
            UpdateChecker.enabledKey: enabled
        ])).isDue
    }

    @Test("The check is due a day after the last one, and only while it is on")
    func dueOnceADay() {
        #expect(!isDue(after: 60))
        #expect(!isDue(after: Self.day - 60))
        #expect(isDue(after: Self.day + 60))
        #expect(!isDue(after: Self.day + 60, enabled: false))
        #expect(UpdateChecker(defaults: MemoryDefaults([:])).isDue, "never checked before")
    }

    @Test("A last check that lies ahead, from a clock that was wrong, does not stop the check")
    func clockWasAhead() {
        #expect(isDue(after: -365 * Self.day))
    }

    @Test("A saved release comes back at launch only while the daily check can take it away again", arguments: [true, false])
    func savedRelease(enabled: Bool) {
        let checker = UpdateChecker(defaults: MemoryDefaults([
            UpdateChecker.enabledKey: enabled,
            UpdateChecker.knownVersionKey: "999999.0",
            UpdateChecker.knownPageKey: "https://github.com/goranimperator/imperator-island/releases/tag/v999999.0"
        ]))
        checker.restoreKnownRelease()
        #expect(checker.available?.version == (enabled ? "999999.0" : nil))
    }
}
