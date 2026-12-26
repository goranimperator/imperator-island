import Darwin
import Foundation
import Synchronization
import Testing
@testable import IslandCore

/// The reset stops a system daemon, so its order matters as much as its result: the
/// daemon must come back whatever fails, and none of the waiting may happen on the main
/// thread. These run the sequence against a fake system.
@Suite("Notification Center reset")
struct NotificationCenterResetTests {
    /// What the fake system was asked to do, in order, and whether any of it ran on the
    /// main thread.
    final class Recorder: Sendable {
        let steps = Mutex<[String]>([])
        let ranOnMain = Mutex(false)

        func note(_ step: String) {
            steps.withLock { $0.append(step) }
            if pthread_main_np() != 0 { ranOnMain.withLock { $0 = true } }
        }
    }

    private static let store = NotificationDatabase(databaseURL: URL(fileURLWithPath: "/nonexistent/db"))

    private func system(
        _ recorder: Recorder,
        location: NotificationDatabase.Location = .found(store),
        deleteFails: Bool = false,
        kickstartStatus: Int32 = 0,
        rowsLeft: Int = 0
    ) -> NotificationCenterReset.System {
        NotificationCenterReset.System(
            locate: {
                recorder.note("locate")
                return location
            },
            run: { path, arguments in
                let tool = URL(fileURLWithPath: path).lastPathComponent
                recorder.note(([tool] + arguments.filter { !$0.hasPrefix("-") && Int($0) == nil }).joined(separator: " "))
                switch tool {
                case "pgrep": return (0, "4242\n")
                case "launchctl": return (kickstartStatus, "")
                default: return (0, "")
                }
            },
            isAlive: { _ in false },
            delete: { _ in
                recorder.note("delete")
                if deleteFails { throw NotificationDatabase.AccessError.unreadable("locked") }
            },
            count: { _ in
                recorder.note("count")
                return rowsLeft
            },
            sleep: { _ in },
            log: { _ in }
        )
    }

    @MainActor
    @Test("Called from the main actor, every step runs off the main thread")
    func runsOffTheMainThread() async {
        let recorder = Recorder()
        let outcome = await NotificationCenterReset(system: system(recorder), settleTime: .zero).run()
        #expect(outcome == .cleared(rowsLeft: 0))
        #expect(recorder.steps.withLock { $0.contains("delete") })
        #expect(recorder.ranOnMain.withLock { $0 } == false)
    }

    @Test("The daemon stops before the delete and starts after it")
    func stopsDeletesThenRestarts() async {
        let recorder = Recorder()
        let outcome = await NotificationCenterReset(system: system(recorder, rowsLeft: 3), settleTime: .zero).run()
        #expect(outcome == .cleared(rowsLeft: 3))
        let steps = recorder.steps.withLock { $0 }
        let kill = steps.firstIndex(of: "killall usernoted")
        let delete = steps.firstIndex(of: "delete")
        let kickstart = steps.firstIndex { $0.hasPrefix("launchctl kickstart") }
        #expect(kill != nil && delete != nil && kickstart != nil)
        if let kill, let delete, let kickstart {
            #expect(kill < delete && delete < kickstart)
        }
        #expect(steps.contains("killall NotificationCenter"), "the list UI is restarted too")
        #expect(steps.last == "count", "the answer is counted, not assumed")
    }

    @Test("A failed delete still brings the daemon back")
    func failedDeleteRestartsTheDaemon() async {
        let recorder = Recorder()
        let outcome = await NotificationCenterReset(system: system(recorder, deleteFails: true), settleTime: .zero).run()
        #expect(outcome == .failed("Could not delete the store rows"))
        let steps = recorder.steps.withLock { $0 }
        #expect(steps.contains { $0.hasPrefix("launchctl kickstart") }, "a stopped daemon is never left stopped")
        #expect(!steps.contains("count"))
    }

    @Test("No access means the daemon is never touched")
    func missingAccessLeavesTheDaemonAlone() async {
        let recorder = Recorder()
        let outcome = await NotificationCenterReset(
            system: system(recorder, location: .permissionDenied("/db2")),
            settleTime: .zero
        ).run()
        #expect(outcome == .failed("Full Disk Access is missing"))
        #expect(recorder.steps.withLock { $0 } == ["locate"])
    }

    @Test("A kickstart that reports failure while the daemon runs is still a restart")
    func kickstartFailureWithRunningDaemonSucceeds() async {
        let recorder = Recorder()
        let outcome = await NotificationCenterReset(
            system: system(recorder, kickstartStatus: 113),
            settleTime: .zero
        ).run()
        #expect(outcome == .cleared(rowsLeft: 0))
    }
}
