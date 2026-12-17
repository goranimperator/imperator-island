import Foundation
import Synchronization
import Testing
@testable import IslandCore

@Suite("Store copy in WAL mode")
struct StoreSnapshotTests {
    private let store: WriteAheadLogStore

    init() throws {
        store = try WriteAheadLogStore()
    }

    @Test("A row that is only in the write ahead log is read")
    func rowInTheLogIsRead() throws {
        try store.insert(1...5)
        let database = NotificationDatabase(databaseURL: store.url)
        #expect(try database.maxRecordID() == 5)
        #expect(try database.missingRecordIDs(from: [1, 5]).isEmpty)
    }

    /// `db` is copied, the daemon then empties the log into the original, and the log that is
    /// copied next holds nothing. Both copies are whole files, and together they are a store
    /// from before the last rows.
    @Test("A checkpoint between the two file copies loses no rows")
    func checkpointDuringTheCopyLosesNoRows() throws {
        try store.insert(1...5)
        try store.checkpoint()
        try store.insert(6...10)
        let interrupted = Mutex(false)
        nonisolated(unsafe) let store = store
        let database = NotificationDatabase(databaseURL: store.url) { source in
            let data = try Data(contentsOf: source)
            let first = interrupted.withLock { done in
                defer { done = true }
                return !done
            }
            if first { try store.checkpoint() }
            return data
        }
        #expect(try database.missingRecordIDs(from: [6, 7, 8, 9, 10]).isEmpty)
        #expect(try database.maxRecordID() == 10)
    }

    @Test("A store that never holds still is an error, not an old answer")
    func storeThatNeverHoldsStill() throws {
        try store.insert(1...5)
        let next = Mutex<Int64>(6)
        nonisolated(unsafe) let store = store
        let database = NotificationDatabase(databaseURL: store.url) { source in
            let data = try Data(contentsOf: source)
            let id = next.withLock { value in
                defer { value += 1 }
                return value
            }
            try store.insert(id...id)
            return data
        }
        #expect(throws: NotificationDatabase.AccessError.self) { try database.maxRecordID() }
    }

    @Test("Old copies on disk are deleted, and nothing else is")
    func oldCopiesAreDeleted() throws {
        let manager = FileManager.default
        let old = store.folder.appendingPathComponent("ImperatorIslandStore/some-read", isDirectory: true)
        try manager.createDirectory(at: old, withIntermediateDirectories: true)
        try Data("text".utf8).write(to: old.appendingPathComponent("db"))
        NotificationDatabase.removeOldCopies(in: store.folder)
        #expect(!manager.fileExists(atPath: old.deletingLastPathComponent().path))
        #expect(manager.fileExists(atPath: store.url.path))
    }

    /// Every state the daemon leaves the two files in: rows only in the log, a page written
    /// many times, rows deleted, a log that was started again over old frames, and a store
    /// that shrank. SQLite's own reading of the same files is the answer to match.
    @Test("The log is folded in the way SQLite does it")
    func logMatchesSQLite() throws {
        let database = NotificationDatabase(databaseURL: store.url)
        func check(_ label: Comment) throws {
            let expected = try store.ids()
            #expect(try database.fetch(after: 0, limit: 5000).map(\.id) == expected, label)
            #expect(try database.recordCount() == expected.count, label)
        }
        try check("an empty table")
        try store.insert(1...300)
        try check("everything in the log")
        try store.exec("PRAGMA wal_checkpoint(PASSIVE)")
        try check("log and database hold the same")
        try store.insert(301...310)
        try check("a log that was started again over old frames")
        try store.exec("DELETE FROM record WHERE rec_id % 2 = 0")
        try check("rows deleted in the log")
        try store.checkpoint()
        try store.exec("DELETE FROM record WHERE rec_id > 20")
        try store.exec("VACUUM")
        try check("a store that shrank")
        try store.exec("BEGIN")
        try store.exec("PRAGMA cache_size=1")
        try store.exec("UPDATE record SET presented = 0")
        try store.exec("ROLLBACK")
        try check("a transaction that was taken back")
    }

    @Test("A log that ends in the middle of a write is read up to the last whole transaction")
    func tornLogIsReadToTheLastCommit() throws {
        try store.insert(1...5)
        let whole = try Data(contentsOf: URL(fileURLWithPath: store.url.path + "-wal"))
        let database = NotificationDatabase(databaseURL: store.url) { url in
            url.lastPathComponent == "db-wal" ? whole.dropLast(100) : try Data(contentsOf: url)
        }
        #expect(try database.maxRecordID() == 4)
        var damaged = whole
        damaged[damaged.count - 50] ^= 0xFF
        let bytes = damaged
        let second = NotificationDatabase(databaseURL: store.url) { url in
            url.lastPathComponent == "db-wal" ? bytes : try Data(contentsOf: url)
        }
        #expect(try second.maxRecordID() == 4, "a frame with a wrong checksum does not count")
    }

    /// The app stopped at id 10. Rows 9 and 10 were then removed, and three new ones took
    /// the ids 9, 10 and 11 while it was closed.
    @Test("Rows that landed on used ids while the app was closed are found")
    func reusedIDsWhileClosed() throws {
        try store.insert(1...10)
        let database = NotificationDatabase(databaseURL: store.url)
        let seen = try #require(try database.fetch(after: 9).first).deliveredAt
        try store.exec("DELETE FROM record WHERE rec_id >= 9")
        try store.insert(9...11, deliveredFrom: 800_000_100)
        let start = ResumePoint.start(storedRecordID: 10, storedDelivery: seen, newest: try database.maxRecordID())
        let read = try database.read(after: start.recordID, deliveredAfter: start.deliveredAt, tracked: [])
        #expect((read.newer + read.page.items).map(\.id).sorted() == [9, 10, 11])
    }

    @Test("A store that was cleared while the app was closed loses nothing new")
    func clearedWhileClosed() throws {
        try store.insert(1...10)
        let database = NotificationDatabase(databaseURL: store.url)
        let seen = try #require(try database.fetch(after: 9).first).deliveredAt
        try store.exec("DELETE FROM record")
        try store.insert(1...4, deliveredFrom: 800_000_100)
        let start = ResumePoint.start(storedRecordID: 10, storedDelivery: seen, newest: try database.maxRecordID())
        let read = try database.read(after: start.recordID, deliveredAfter: start.deliveredAt, tracked: [])
        #expect((read.newer + read.page.items).map(\.id).sorted() == [1, 2, 3, 4])
    }

    @Test("Without a saved time, or with one ahead of the clock, a run starts now")
    func startWithoutATime() {
        let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
        #expect(ResumePoint.start(storedRecordID: nil, storedDelivery: nil, newest: 7, now: now)
            == ResumePoint(recordID: 7, deliveredAt: now))
        #expect(ResumePoint.start(storedRecordID: 5, storedDelivery: now + 60, newest: 7, now: now)
            == ResumePoint(recordID: 5, deliveredAt: now))
    }

    /// A page the copy cannot read ends the query early. Taken for the end of the table, every
    /// row behind it would count as cleared and leave the island.
    @Test("A damaged store is an error, not a store with fewer rows")
    func damagedStoreIsAnError() throws {
        try store.insert(1...400)
        try store.checkpoint()
        store.close()
        let handle = try FileHandle(forUpdating: store.url)
        let size = try handle.seekToEnd()
        try handle.seek(toOffset: size / 2)
        try handle.write(contentsOf: Data(repeating: 0xFF, count: Int(size / 2)))
        try handle.close()
        let database = NotificationDatabase(databaseURL: store.url)
        #expect(throws: NotificationDatabase.AccessError.self) {
            try database.missingRecordIDs(from: Array(1...400))
        }
        #expect(throws: NotificationDatabase.AccessError.self) { try database.recordCount() }
    }
}
