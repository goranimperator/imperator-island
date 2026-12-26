import Foundation
import IslandCore
import Testing
@testable import ImperatorIslandApp

/// Restarting Notification Center takes the widgets off the desktop for a moment, so it must
/// only happen when there is no other way.
@Suite("Clear all, in place or by a restart", .serialized)
struct NotificationCenterClearerTests {
    @Test("Nothing is restarted when Notification Center cleared its own list")
    func inPlace() async {
        var restarts = 0
        var lines: [String] = []
        let outcome = await NotificationCenterClearer.clear(
            inPlace: {},
            restarting: {
                restarts += 1
                return .cleared(rowsLeft: 0)
            },
            log: { lines.append($0) }
        )
        #expect(outcome == .inPlace)
        #expect(restarts == 0)
        #expect(lines == ["done in Notification Center, nothing restarted"])
    }

    /// Notification Center belongs to the run until the end, so a click opens the app instead of
    /// waiting for the panel or meeting the restart.
    @Test("What could not be cleared in place is cleared by one restart, and the log says why first")
    func restarts() async {
        var events: [String] = []
        var running: [Bool] = []
        #expect(!NotificationCenterClearer.isRunning)
        let outcome = await NotificationCenterClearer.clear(
            inPlace: { () throws(NotificationCenterPanel.Failure) in
                running.append(NotificationCenterClearer.isRunning)
                throw .init(reason: "Accessibility is off")
            },
            restarting: {
                running.append(NotificationCenterClearer.isRunning)
                events.append("restart")
                return .cleared(rowsLeft: 2)
            },
            log: { events.append($0) }
        )
        #expect(outcome == .restarted(.cleared(rowsLeft: 2)))
        #expect(events == ["Accessibility is off, restarting Notification Center", "restart"])
        #expect(running == [true, true])
        #expect(!NotificationCenterClearer.isRunning)
    }

    @Test("The button and the menu are known by their names in every language that Notification Center speaks")
    func names() {
        #expect(NotificationCenterClearer.buttonNames.isSuperset(of: ["Clear All", "Rensa alla"]))
        #expect(NotificationCenterClearer.buttonNames.count > 30)
        #expect(NotificationCenterClearer.menuItemNames.isSuperset(of: ["Clear All Notifications", "Rensa alla notiser"]))
        #expect(NotificationCenterClearer.menuItemNames.count > 30)
    }

    /// Clear all counts on the pauses: without them it asks for the windows of the whole
    /// system thousands of times a second.
    @Test("A wait rests between two questions, also when nothing can wake it")
    func waiting() async {
        let asked = await withCheckedContinuation { continuation in
            Thread {
                var count = 0
                NotificationCenterPanel.wait(0.4, every: 0.04) {
                    count += 1
                    return false
                }
                continuation.resume(returning: count)
            }.start()
        }
        #expect((3...12).contains(asked))
    }
}
