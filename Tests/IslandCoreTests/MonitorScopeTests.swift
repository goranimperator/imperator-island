import Testing
@testable import IslandCore

/// Global monitors wake the app for every matching event on the Mac. These pin that the
/// island's pointer monitors exist only between `activate` and `deactivate`.
@Suite("Monitor scope")
struct MonitorScopeTests {
    final class FakeMonitors {
        var installs = 0
        var live: Set<Int> = []
        var next = 0

        func install() -> [Any] {
            installs += 1
            let tokens = (0..<3).map { _ -> Int in
                next += 1
                live.insert(next)
                return next
            }
            return tokens
        }

        func remove(_ token: Any) {
            if let token = token as? Int { live.remove(token) }
        }
    }

    @Test("Nothing is installed until the island needs it")
    func inactiveByDefault() {
        let fake = FakeMonitors()
        let scope = MonitorScope(install: fake.install, remove: fake.remove)
        #expect(!scope.isActive)
        #expect(fake.installs == 0)
        #expect(fake.live.isEmpty)
    }

    @Test("Activating twice installs once")
    func activateIsIdempotent() {
        let fake = FakeMonitors()
        let scope = MonitorScope(install: fake.install, remove: fake.remove)
        scope.activate()
        scope.activate()
        #expect(fake.installs == 1)
        #expect(scope.count == 3)
        #expect(fake.live.count == 3)
    }

    @Test("Deactivating removes every monitor it installed")
    func deactivateRemovesAll() {
        let fake = FakeMonitors()
        let scope = MonitorScope(install: fake.install, remove: fake.remove)
        scope.activate()
        scope.deactivate()
        #expect(!scope.isActive)
        #expect(scope.count == 0)
        #expect(fake.live.isEmpty)
        scope.deactivate()
        #expect(fake.live.isEmpty, "a second deactivate is harmless")
    }

    @Test("Each showing gets fresh monitors")
    func reactivateInstallsAgain() {
        let fake = FakeMonitors()
        let scope = MonitorScope(install: fake.install, remove: fake.remove)
        scope.activate()
        scope.deactivate()
        scope.activate()
        #expect(fake.installs == 2)
        #expect(fake.live.count == 3, "only the current showing's monitors are live")
    }
}
