import Foundation
import Testing

@testable import IslandCore

/// The reader on a store of its own, in WAL mode like the real one.
@Suite("Store reader")
struct StoreReaderTests {
    /// Where the store is and what is kept between runs.
    private final class Surroundings {
        var location = NotificationDatabase.Location.missing
        var lookups = 0
        var recordID: Int64?
        var deliveredAt: Date?
    }

    private let store: WriteAheadLogStore
    private let kept = Surroundings()
    private let start = SuspendingClock.now
    /// Later than the clock, so rows delivered from here on are newer than a first run.
    private let soon = Int64(Date.now.timeIntervalSinceReferenceDate) + 10

    init() throws {
        store = try WriteAheadLogStore()
        kept.location = .found(NotificationDatabase(databaseURL: store.url))
    }

    private func makeReader() -> StoreReader {
        StoreReader(
            locate: { [kept] in
                kept.lookups += 1
                return kept.location
            },
            load: { [kept] in (kept.recordID, kept.deliveredAt) },
            save: { [kept] in
                kept.recordID = $0.recordID
                kept.deliveredAt = $0.deliveredAt
            }
        )
    }

    private func after(_ seconds: Int) -> SuspendingClock.Instant { start.advanced(by: .seconds(seconds)) }

    // MARK: - What is new

    @Test("A first run starts at the newest row and shows no history")
    func firstRun() throws {
        try store.insert(1...3)
        var reader = makeReader()
        let outcome = reader.read()
        #expect(outcome.fresh.isEmpty)
        #expect(outcome.state == .reading(0))
        #expect(kept.recordID == 3)
    }

    @Test("Rows that arrive are handed out once, oldest first")
    func newRows() throws {
        var reader = makeReader()
        _ = reader.read()
        try store.insert(1...2, deliveredFrom: soon)
        let outcome = reader.read()
        #expect(outcome.fresh.map(\.id) == [1, 2])
        #expect(outcome.state == .reading(2))
        #expect(kept.recordID == 2)
        #expect(kept.deliveredAt == Date(timeIntervalSinceReferenceDate: Double(soon + 2)))
        #expect(reader.read(force: true).fresh.isEmpty)
    }

    @Test("Rows that landed while the app was closed are shown at the next launch")
    func rowsWhileClosed() throws {
        try store.insert(1...5)
        kept.recordID = 2
        var reader = makeReader()
        #expect(reader.read().fresh.map(\.id) == [3, 4, 5])
    }

    @Test("A new row that got an old id is still new")
    func reusedID() throws {
        try store.insert(1...3)
        var reader = makeReader()
        _ = reader.read()
        try store.exec("DELETE FROM record WHERE rec_id = 3")
        try store.insert(3...3, deliveredFrom: soon)
        #expect(reader.read().fresh.map(\.id) == [3])
    }

    @Test("A store that is opened again goes on from this run's own time")
    func reopened() throws {
        try store.insert(1...3)
        kept.recordID = 3
        kept.deliveredAt = Date(timeIntervalSinceReferenceDate: 800_000_003)
        var reader = makeReader()
        _ = reader.read()
        // A test build beside the installed app shares the saved position.
        kept.deliveredAt = .now
        reader.reset()
        try store.exec("DELETE FROM record WHERE rec_id = 3")
        try store.insert(3...3, deliveredFrom: 800_000_100)
        #expect(reader.read().fresh.map(\.id) == [3])
    }

    @Test("Rows with new and with reused ids come in the order they were delivered")
    func deliveryOrder() throws {
        try store.insert(1...3)
        var reader = makeReader()
        _ = reader.read()
        try store.exec("DELETE FROM record WHERE rec_id = 2")
        try store.insert(4...4, deliveredFrom: soon + 100)
        try store.insert(2...2, deliveredFrom: soon)
        #expect(reader.read().fresh.map(\.id) == [2, 4])
    }

    @Test("A full page is read on, though the store did not change")
    func fullPage() throws {
        var reader = makeReader()
        _ = reader.read()
        try store.insert(1...Int64(PageBacklog.limit + 5))
        let first = reader.read()
        #expect(first.fresh.count == PageBacklog.limit)
        #expect(first.readOn)
        let rest = reader.read()
        #expect(rest.fresh.count == 5)
        #expect(!rest.readOn)
    }

    // MARK: - What is gone

    @Test("A row that left the store goes at once")
    func oneRowGone() throws {
        try store.insert(1...3)
        var reader = makeReader()
        _ = reader.read(tracked: { [1, 2, 3] })
        try store.exec("DELETE FROM record WHERE rec_id = 2")
        let outcome = reader.read(tracked: { [1, 2, 3] })
        #expect(outcome.vanished == [2])
        #expect(!outcome.recheck)
    }

    @Test("A store that is empty for a moment clears nothing and replays nothing")
    func daemonRestarts() throws {
        try store.insert(1...3)
        var reader = makeReader()
        _ = reader.read(tracked: { [1, 2, 3] })
        try store.exec("DELETE FROM record")
        let empty = reader.read(tracked: { [1, 2, 3] })
        #expect(empty.vanished.isEmpty)
        #expect(empty.recheck)
        #expect(kept.recordID == 3, "a position set back to zero would show the whole history again")

        try store.insert(1...3)
        let back = reader.read(tracked: { [1, 2, 3] })
        #expect(back.fresh.isEmpty)
        #expect(back.vanished.isEmpty)
        #expect(!back.recheck)
    }

    @Test("A store that is still empty at the second look was cleared")
    func clearedInNotificationCenter() throws {
        try store.insert(1...3)
        var reader = makeReader()
        _ = reader.read(tracked: { [1, 2, 3] })
        try store.exec("DELETE FROM record")
        _ = reader.read(tracked: { [1, 2, 3] })
        reader.forgetSignature()
        #expect(reader.read(tracked: { [1, 2, 3] }).vanished == [1, 2, 3])
    }

    /// Notification Center hands out the ids from the start again. The store is written in
    /// several goes, so a row can be read before one that was delivered earlier is there.
    @Test(
        "After the store was emptied, rows written out of their order of delivery are all shown",
        arguments: [0, 4], [true, false]
    )
    func idsStartOver(secondsApart: Int64, isSeenEmpty: Bool) throws {
        try store.insert(1...3)
        kept.recordID = 3
        kept.deliveredAt = Date(timeIntervalSinceReferenceDate: 800_000_003)
        let later: Int64 = 800_000_100
        var reader = makeReader()
        _ = reader.read()
        try store.exec("DELETE FROM record")
        if isSeenEmpty { #expect(reader.read().fresh.isEmpty) }
        try store.insert(1...1, deliveredFrom: later + 1 + secondsApart)
        #expect(reader.read().fresh.map(\.id) == [1])
        try store.insert(2...2, deliveredFrom: later)
        #expect(reader.read().fresh.map(\.id) == [2])
        try store.exec("INSERT INTO record SELECT 3, app_id, data, NULL, presented FROM record WHERE rec_id = 2")
        #expect(reader.read().fresh.map(\.id) == [3])
    }

    @Test("A daemon that writes its history back after a restart, bit by bit, shows only what is new")
    func historyComesBack() throws {
        try store.insert(1...6)
        var reader = makeReader()
        _ = reader.read()
        try store.exec("DELETE FROM record")
        _ = reader.read()
        try store.insert(1...2)
        let back = reader.read()
        #expect(back.fresh.isEmpty)
        #expect(back.health == nil, "rows left out as history are no sign of a parser that fails")
        // A new row in the middle does not let the rest of the history through.
        try store.insert(3...3, deliveredFrom: soon)
        #expect(reader.read().fresh.map(\.id) == [3])
        try store.insert(4...6)
        try store.insert(7...7, deliveredFrom: soon)
        #expect(reader.read().fresh.map(\.id) == [7])
        #expect(kept.recordID == 7)
    }

    @Test("What this run has shown is history too when the daemon writes it back")
    func shownRowsComeBack() throws {
        kept.deliveredAt = Date(timeIntervalSinceReferenceDate: 800_000_000)
        var reader = makeReader()
        _ = reader.read()
        try store.insert(1...3)
        #expect(reader.read().fresh.map(\.id) == [1, 2, 3])
        try store.exec("DELETE FROM record")
        _ = reader.read()
        try store.insert(1...3)
        #expect(reader.read().fresh.isEmpty)
    }

    @Test("Nor does a history longer than a page let old rows through")
    func longHistoryComesBack() throws {
        let last = Int64(PageBacklog.limit + 60)
        try store.insert(1...last)
        var reader = makeReader()
        _ = reader.read()
        try store.exec("DELETE FROM record")
        _ = reader.read()
        try store.insert(1...100)
        try store.insert(101...101, deliveredFrom: soon)
        try store.insert(102...last)
        let first = reader.read()
        #expect(first.fresh.map(\.id) == [101])
        #expect(first.readOn)
        #expect(reader.read().fresh.isEmpty)
    }

    private enum StartingOver: CaseIterable { case wake, relaunch, afterClearAll }

    /// Two looks at the empty store, as after every clear, and then a start in the middle.
    @Test("A reader that starts over while the store is empty does not show the history either", arguments: StartingOver.allCases)
    private func startsOverInTheMiddle(_ way: StartingOver) throws {
        try store.insert(1...6)
        var reader = makeReader()
        _ = reader.read()
        try store.exec("DELETE FROM record")
        _ = reader.read()
        _ = reader.read(force: true)
        #expect(kept.recordID == 6, "a position set back to zero would show the whole history again")
        switch way {
        case .wake: reader.reset()
        case .relaunch: reader = makeReader()
        case .afterClearAll: reader.resync()
        }
        _ = reader.read(force: true)
        try store.insert(1...6)
        try store.insert(7...7, deliveredFrom: soon)
        #expect(reader.read().fresh.map(\.id) == [7])
    }

    @Test("A clock that was set back does not hide what comes after the store was emptied")
    func clockSetBack() throws {
        var reader = makeReader()
        _ = reader.read()
        try store.insert(1...1, deliveredFrom: soon + 100_000)
        _ = reader.read()
        try store.exec("DELETE FROM record")
        _ = reader.read()
        try store.insert(1...1, deliveredFrom: soon)
        #expect(reader.read().fresh.map(\.id) == [1])
    }

    @Test("After Clear all the old position does not count")
    func afterClearAll() throws {
        try store.insert(1...3)
        var reader = makeReader()
        _ = reader.read()
        try store.exec("DELETE FROM record")
        // The daemon starts again and writes old rows back, one of them past the old position.
        try store.insert(1...4)
        reader.resync()
        #expect(reader.read(force: true).fresh.isEmpty)
        #expect(kept.recordID == 4)
        try store.insert(5...5, deliveredFrom: soon)
        #expect(reader.read().fresh.map(\.id) == [5])
    }

    // MARK: - When the store cannot be read

    @Test("Without a store or without access it asks again after three seconds and says so once", arguments: [
        (NotificationDatabase.Location.permissionDenied("/db2"), StoreReader.State.permissionDenied("/db2")),
        (.missing, .missing),
    ])
    func noStore(location: NotificationDatabase.Location, state: StoreReader.State) throws {
        let found = kept.location
        kept.location = location
        var reader = makeReader()
        #expect(reader.read(now: start).state == state)
        #expect(reader.accessProblem)
        _ = reader.read(force: true, now: after(2))
        #expect(kept.lookups == 1)
        #expect(reader.read(now: after(3)).state == nil)
        #expect(kept.lookups == 2)

        kept.location = found
        #expect(reader.read(now: after(6)).state == .reading(0))
        #expect(!reader.accessProblem)
    }

    @Test("A read that fails starts over, and the same failure is reported once")
    func failedRead() throws {
        let broken = store.folder.appendingPathComponent("broken")
        try Data("not a database".utf8).write(to: broken)
        let found = kept.location
        kept.location = .found(NotificationDatabase(databaseURL: broken))
        var reader = makeReader()
        let first = reader.read(now: start)
        guard case .failed = first.state else {
            Issue.record("a store that is not a database is a failure, not \(String(describing: first.state))")
            return
        }
        #expect(first.startsOver)
        #expect(!reader.hasStore)
        #expect(!reader.accessProblem)
        let second = reader.read(now: after(3))
        #expect(second.startsOver)
        #expect(second.state == nil)

        kept.location = found
        #expect(reader.read(now: after(6)).state == .reading(0))
        #expect(reader.hasStore)
    }

    // MARK: - A quiet store

    @Test("A store that did not change is not copied again")
    func quietStore() throws {
        var reader = makeReader()
        #expect(reader.read().copiedStore)
        #expect(!reader.read().copiedStore)
        #expect(reader.read(force: true).copiedStore)
        try store.insert(1...1)
        #expect(reader.read().copiedStore)
    }

    @Test("A look tells a quiet store from one that changed, went away or was never found")
    func looks() throws {
        var reader = makeReader()
        #expect(reader.look() == .noStore)
        _ = reader.read()
        #expect(reader.look() == .quiet)
        try store.insert(1...1)
        #expect(reader.look() == .changed)
        store.close()
        try FileManager.default.removeItem(at: store.url)
        #expect(reader.look() == .gone)
        #expect(!reader.hasStore)
    }

    @Test("A minute without a good read is a dead reader, five minutes apart at most")
    func staleReader() {
        var reader = makeReader()
        _ = reader.read(now: start)
        #expect(reader.staleFor(now: after(60)) == nil)
        #expect(reader.staleFor(now: after(61)) == .seconds(61))
        #expect(reader.staleFor(now: after(120)) == nil)
        #expect(reader.staleFor(now: after(361)) == nil)
        #expect(reader.staleFor(now: after(362)) == .seconds(362))
    }

    @Test("A quiet look or read counts as a good one")
    func quietIsHealthy() {
        var reader = makeReader()
        _ = reader.read(now: start)
        #expect(reader.look(now: after(50)) == .quiet)
        #expect(reader.staleFor(now: after(100)) == nil)
        _ = reader.read(now: after(100))
        #expect(reader.staleFor(now: after(150)) == nil)
    }

    @Test("Missing access is not a dead reader")
    func deniedIsNotStale() {
        kept.location = .permissionDenied("/db2")
        var reader = makeReader()
        _ = reader.read(now: start)
        #expect(reader.staleFor(now: after(1000)) == nil)
    }

    // MARK: - The parser's health

    @Test("The parser's health is asked for once a launch, and once more when a row has no text")
    func healthOnce() throws {
        try store.insert(1...2)
        var reader = makeReader()
        #expect(reader.read().health?.parsedRecords == 2)
        #expect(reader.read(force: true).health == nil)
        for id in 3...4 {
            let data = try PropertyListSerialization.data(fromPropertyList: ["other": id], format: .binary, options: 0)
            let blob = data.map { String(format: "%02x", $0) }.joined()
            try store.exec("INSERT INTO record VALUES (\(id), 1, x'\(blob)', 800000000, 1)")
            let health = reader.read().health
            #expect(health?.unparsedShapes == (id == 3 ? ["other"] : nil))
        }
        #expect(kept.recordID == 4, "a row nobody can read is passed, not asked for again")
    }

    @Test("Only a reader that works is ready, and only one that does not has a problem to tell")
    func states() {
        #expect(StoreReader.State.reading(1).isReady)
        #expect(StoreReader.State.reading(1).sentence == "1 notification read")
        #expect(StoreReader.State.reading(2).problem == nil)
        #expect(StoreReader.State.starting.problem == nil)
        #expect(!StoreReader.State.starting.isReady)
        #expect(StoreReader.State.permissionDenied("/db2").problem == "Full Disk Access is off")
        #expect(StoreReader.State.failed("x").problem == "Notifications cannot be read")
    }
}
