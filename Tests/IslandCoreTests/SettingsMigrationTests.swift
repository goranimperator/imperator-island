import Foundation
import Testing
@testable import IslandCore

@Suite("Settings migration")
struct SettingsMigrationTests {
    private func suite() -> (defaults: UserDefaults, name: String) {
        let name = "IslandMigrationTests-\(UUID().uuidString)"
        return (UserDefaults(suiteName: name)!, name)
    }

    @Test("Saved settings move to the new domain once")
    func movesSettingsOnce() {
        let old = suite()
        let new = suite()
        defer {
            UserDefaults.standard.removePersistentDomain(forName: old.name)
            UserDefaults.standard.removePersistentDomain(forName: new.name)
        }
        old.defaults.set(5, forKey: "displaySeconds")
        old.defaults.set(NSNumber(value: Int64(4242)), forKey: "lastSeenRecordID")
        old.defaults.set("keep out", forKey: "unrelated")

        let copied = SettingsMigration.run(
            from: old.defaults,
            to: new.defaults,
            keys: ["displaySeconds", "lastSeenRecordID"],
            doneKey: "migrated"
        )
        #expect(Set(copied) == ["displaySeconds", "lastSeenRecordID"])
        #expect(new.defaults.integer(forKey: "displaySeconds") == 5)
        #expect((new.defaults.object(forKey: "lastSeenRecordID") as? NSNumber)?.int64Value == 4242)
        #expect(new.defaults.object(forKey: "unrelated") == nil, "only the named keys move")

        old.defaults.set(1, forKey: "displaySeconds")
        let second = SettingsMigration.run(
            from: old.defaults,
            to: new.defaults,
            keys: ["displaySeconds"],
            doneKey: "migrated"
        )
        #expect(second.isEmpty)
        #expect(new.defaults.integer(forKey: "displaySeconds") == 5, "a later launch never overwrites")
    }

    @Test("A value the new domain already holds is kept")
    func newValueWins() {
        let old = suite()
        let new = suite()
        defer {
            UserDefaults.standard.removePersistentDomain(forName: old.name)
            UserDefaults.standard.removePersistentDomain(forName: new.name)
        }
        old.defaults.set(5, forKey: "displaySeconds")
        new.defaults.set(2, forKey: "displaySeconds")
        let copied = SettingsMigration.run(from: old.defaults, to: new.defaults, keys: ["displaySeconds"], doneKey: "migrated")
        #expect(copied.isEmpty)
        #expect(new.defaults.integer(forKey: "displaySeconds") == 2)
    }

    @Test("An empty old domain still marks the migration done")
    func emptyOldDomainIsDone() {
        let old = suite()
        let new = suite()
        defer {
            UserDefaults.standard.removePersistentDomain(forName: old.name)
            UserDefaults.standard.removePersistentDomain(forName: new.name)
        }
        #expect(SettingsMigration.run(from: old.defaults, to: new.defaults, keys: ["displaySeconds"], doneKey: "migrated").isEmpty)
        #expect(new.defaults.bool(forKey: "migrated"))
    }
}
