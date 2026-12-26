import Testing
@testable import IslandCore

/// Clear all in Notification Center's own panel, played out in looks: what the panel shows,
/// and how many milliseconds into the run.
@Suite("The sweep of Notification Center")
struct NotificationCenterSweepTests {
    private typealias Look = NotificationCenterSweep.Look
    private typealias Step = NotificationCenterSweep.Step

    /// Only notifications seen before, below the heading with its button.
    private let seen = Look.list(new: [], hasButton: true)
    private func new(_ rows: String...) -> Look { .list(new: Set(rows), hasButton: false) }
    private func newAndSeen(_ rows: String...) -> Look { .list(new: Set(rows), hasButton: true) }

    private func steps(_ looks: (Int, Look)...) -> [Step] {
        var sweep = NotificationCenterSweep()
        return looks.map { sweep.next($0.1, at: .milliseconds($0.0)) }
    }

    // MARK: - The usual ways through

    @Test("Notifications seen before go with one press")
    func allSeen() {
        #expect(steps(
            (0, .nothing), (40, seen), (130, seen), (140, seen), (160, .empty), (250, .empty), (260, .empty)
        ) == [.wait, .wait, .wait, .press, .wait, .wait, .done])
    }

    @Test("New notifications are shown once first, and go the next time the panel opens")
    func allNew() {
        #expect(steps(
            (40, new("A", "B")), (130, new("A", "B")), (140, new("A", "B")), (700, seen), (720, .empty), (820, .empty)
        ) == [.wait, .wait, .reopen, .press, .wait, .done])
    }

    @Test("With both, one press after a reopening takes them all")
    func newAndSeenTogether() {
        #expect(steps(
            (40, newAndSeen("A")), (140, newAndSeen("A")), (700, seen), (720, .empty), (820, .empty)
        ) == [.wait, .reopen, .press, .wait, .done])
    }

    @Test("A panel that is empty from the start is done, once its rows have had time to arrive")
    func alreadyEmpty() {
        #expect(steps((40, .empty), (380, .empty), (390, .empty)) == [.wait, .wait, .done])
        #expect(steps((40, .empty), (300, seen), (400, seen)) == [.wait, .wait, .press])
    }

    @Test("Rows that load a moment later belong to the ones to clear")
    func slowList() {
        #expect(steps(
            (0, new("A")), (50, new("A", "B")), (140, new("A", "B")), (150, new("A", "B")), (700, seen)
        ) == [.wait, .wait, .wait, .reopen, .press])
    }

    /// Notifications in the style Alerts stand above the heading until they are answered.
    /// Closing the panel does not make them seen, and the button leaves them.
    @Test("What is still new after a reopening is an alert, and the menu takes it with all the rest")
    func alerts() {
        #expect(steps(
            (0, newAndSeen("alert", "A")), (100, newAndSeen("alert", "A")),
            (700, newAndSeen("alert")), (790, newAndSeen("alert")), (800, newAndSeen("alert")), (900, .empty), (1000, .empty)
        ) == [.wait, .reopen, .wait, .wait, .chooseInMenu, .wait, .done])
        #expect(steps(
            (0, new("alert")), (100, new("alert")), (700, new("alert")), (800, new("alert"))
        ) == [.wait, .reopen, .wait, .chooseInMenu])
    }

    // MARK: - What arrives during the run

    @Test("What arrives after the panel was opened again is left alone")
    func arrivalAfterReopening() {
        #expect(steps(
            (0, new("A")), (100, new("A")), (600, newAndSeen("late")), (620, new("late")), (710, new("late")), (720, new("late"))
        ) == [.wait, .reopen, .press, .wait, .wait, .done])
    }

    @Test("What arrives after a press in the first opening is left alone")
    func arrivalAfterPress() {
        #expect(steps(
            (0, seen), (100, seen), (120, .empty), (200, new("late")), (300, new("late"))
        ) == [.wait, .press, .wait, .wait, .done])
    }

    @Test("Several arrivals before the press has taken effect do not use it up")
    func arrivalsUnderThePress() {
        #expect(steps(
            (0, seen), (100, seen), (120, newAndSeen("a")), (140, newAndSeen("a", "b")), (160, newAndSeen("a", "b", "c")),
            (180, newAndSeen("a", "b", "c", "d")), (200, new("a", "b", "c", "d")), (300, new("a", "b", "c", "d"))
        ) == [.wait, .press, .wait, .wait, .wait, .wait, .wait, .done])
    }

    // MARK: - What does not go as it should

    @Test("A press that does nothing is repeated every half second, and given up in the end")
    func deadButton() {
        #expect(steps(
            (0, seen), (100, seen), (590, seen), (600, seen), (1100, seen), (1600, seen), (2100, seen), (2600, seen),
            (3090, seen), (3100, seen)
        ) == [.wait, .press, .wait, .press, .press, .press, .press, .press, .wait, .stuck])
    }

    @Test("A panel that closes under the run is opened again, not taken for an empty list")
    func closedUnderTheRun() {
        #expect(steps(
            (0, seen), (100, seen), (160, .nothing), (650, .nothing), (660, .nothing),
            // Nothing was pressed in this opening, so its rows get their time to arrive.
            (1200, .empty), (1540, .empty), (1550, .empty)
        ) == [.wait, .press, .wait, .wait, .reopen, .wait, .wait, .done])
    }

    @Test("A panel that closed before its list was read is opened again, and then all of it goes")
    func closedAsItOpened() {
        #expect(steps(
            (0, new("A")), (40, .nothing), (540, .nothing), (1100, seen), (1200, seen), (1220, .empty), (1320, .empty)
        ) == [.wait, .wait, .reopen, .wait, .press, .wait, .done])
    }

    @Test("A panel that closes after every press is given up")
    func closedAfterEveryPress() {
        var sweep = NotificationCenterSweep()
        var taken: [Step] = []
        for opening in 0..<10 where taken.last != .stuck {
            for (at, look) in [(0, seen), (100, seen), (150, .nothing), (650, .nothing)] {
                let step = sweep.next(look, at: .milliseconds(opening * 1000 + at))
                if step != .wait { taken.append(step) }
            }
        }
        #expect(taken.prefix(7) == [.press, .reopen, .press, .reopen, .press, .reopen, .stuck])
    }

    @Test("The menu shows on screen, so it is tried twice and then given up")
    func deadMenu() {
        var sweep = NotificationCenterSweep()
        var taken: [Step] = []
        for time in stride(from: 0, to: 9000, by: 50) where taken.last != .stuck {
            let step = sweep.next(new("A"), at: .milliseconds(time))
            if step != .wait { taken.append(step) }
        }
        #expect(taken == [.reopen, .chooseInMenu, .chooseInMenu, .stuck])
    }

    @Test("Looks that never settle end after ten seconds")
    func neverStill() {
        var sweep = NotificationCenterSweep()
        for time in stride(from: 0, to: 10_000, by: 40) {
            #expect(sweep.next(time % 80 == 0 ? new("A") : new("B"), at: .milliseconds(time)) == .wait)
        }
        #expect(sweep.next(new("A"), at: .seconds(10)) == .stuck)
    }

    @Test("The time a step takes does not count as time that the panel stood still")
    func slowReopening() {
        #expect(steps(
            (0, new("A")), (100, new("A")), (5000, new("A")), (5090, new("A")), (5100, new("A"))
        ) == [.wait, .reopen, .wait, .wait, .chooseInMenu])
    }

    // MARK: - From the list to a look

    /// The list as the panel shows it, from the top: `[...]` is a button, `|` the heading.
    private func look(at list: [String]?) -> (look: Look, button: String?) {
        NotificationCenterSweep.look(
            at: list,
            isButton: { $0 == "[Clear All]" },
            id: { $0.hasPrefix("[") || $0 == "|" ? nil : $0 }
        )
    }

    @Test("What stands above the button is new, and what stands below it is not asked for")
    func aboveTheButton() {
        let both = look(at: ["A", "B", "|", "[Clear All]", "C"])
        #expect(both.look == newAndSeen("A", "B"))
        #expect(both.button == "[Clear All]")
        #expect(look(at: ["|", "[Clear All]", "C"]).look == seen)
        #expect(look(at: ["A"]).look == new("A"))
    }

    @Test("Another button is not the button")
    func otherButtons() {
        let more = look(at: ["A", "[3 more]", "B"])
        #expect(more.look == new("A", "B"))
        #expect(more.button == nil)
    }

    @Test("Empty is what the panel says it is: a list nobody can read is not empty")
    func unreadable() {
        #expect(look(at: []).look == .empty)
        #expect(look(at: nil).look == .nothing)
        #expect(look(at: ["|", "[3 more]"]).look == .nothing)
    }

    /// A stack goes by the id of its newest notification, so it changes when one more arrives
    /// while the panel closes.
    @Test("A stack that got another id between two openings is cleared all the same")
    func stackWithAnotherID() {
        #expect(steps(
            (0, look(at: ["stack of 3"]).look), (100, look(at: ["stack of 3"]).look),
            (700, look(at: ["|", "[Clear All]", "stack of 4"]).look)
        ) == [.wait, .reopen, .press])
    }
}
