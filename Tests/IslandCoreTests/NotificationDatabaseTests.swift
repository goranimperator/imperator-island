import Foundation
import SQLite3
import Testing
@testable import IslandCore

/// The live store cannot be read from a test process without Full Disk Access, so
/// these tests build the same schema in a temporary file. They cover the parts the
/// reader controls: cursor semantics, the plist decode, the presented count and the
/// error mapping.
@Suite("Notification store reader")
final class NotificationDatabaseTests {
    private nonisolated let directory: URL
    private let database: NotificationDatabase

    init() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("IslandStoreTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("db")
        try Self.makeStore(at: url)
        self.directory = directory
        self.database = NotificationDatabase(databaseURL: url)
    }

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }

    @Test("Reads title, body and the bundle identifier")
    func readsTitleBodyAndBundleIdentifier() throws {
        let items = try database.fetch(after: 0)
        #expect(items.count == 4, "every row in the store is a notification, presented or not")
        let first = try #require(items.first)
        #expect(first.bundleIdentifier == "com.apple.MobileSMS")
        #expect(first.title == "Anna")
        #expect(first.subtitle == "iMessage")
        #expect(first.body == "See you at six")
        #expect(first.id == 1)
    }

    @Test("Delivery time is Cocoa epoch seconds")
    func deliveredDateIsCocoaEpoch() throws {
        let first = try #require(try database.fetch(after: 0).first)
        // 800_000_000 seconds after 2001-01-01 is 2026-05-22.
        #expect(abs(first.deliveredAt.timeIntervalSinceReferenceDate - 800_000_000) < 0.001)
    }

    @Test("The cursor returns only newer records")
    func cursorReturnsOnlyNewerRecords() throws {
        let later = try database.fetch(after: 3)
        #expect(later.count == 1)
        #expect(later.first?.id == 4)
        #expect(later.first?.title == "Another bounce")
    }

    @Test("Every record after the cursor comes back")
    func everyRecordAfterTheCursorComesBack() throws {
        let later = try database.fetch(after: 1)
        #expect(later.map(\.id) == [2, 3, 4], "the unpresented row is delivered too")
    }

    @Test("Rows macOS did not present are counted, not dropped")
    func unpresentedRowsAreCounted() throws {
        let page = try database.fetchPage(after: 0)
        #expect(page.rawRecords == 4)
        #expect(page.silencedRecords == 1)
        #expect(page.newestRecordID == 4)
    }

    @Test("A row that left the store is reported missing")
    func vanishedRowIsReportedMissing() throws {
        // Rows 1 to 4 are in the fixture, 99 never was: what clearing a notification in
        // Notification Center leaves behind from the reader's point of view.
        let missing = try database.missingRecordIDs(from: [1, 2, 3, 4, 99])
        #expect(missing == [99])
        #expect(try database.missingRecordIDs(from: [1, 2, 3, 4]).isEmpty)
    }

    @Test("The newest row is the max record id")
    func maxRecordIDIsTheNewestRow() throws {
        #expect(try database.maxRecordID() == 4)
    }

    @Test("Rows delivered after a time come back whatever their id")
    func rowsDeliveredAfterATimeComeBack() throws {
        let since = Date(timeIntervalSinceReferenceDate: 800_000_000)
        #expect(try database.notifications(deliveredAfter: since).map(\.id) == [2, 3, 4])
        #expect(try database.notifications(deliveredAfter: .now).isEmpty)
    }

    @Test("A row above the cursor does not hide a reused row below it")
    func rowAboveCursorDoesNotHideReusedRow() throws {
        // Row 4 is above the cursor and row 2 sits below it. The time scan finds both,
        // so the incremental read returning a row cannot bury the other one.
        #expect(try database.fetch(after: 3).map(\.id) == [4])
        let since = Date(timeIntervalSinceReferenceDate: 800_000_005)
        #expect(try database.notifications(deliveredAfter: since).map(\.id) == [2, 3, 4])
    }

    @Test("One read answers all three questions")
    func combinedReadAnswersAllThree() throws {
        let since = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let read = try database.read(after: 1, deliveredAfter: since, tracked: [1, 2, 99])
        #expect(read.page.items.map(\.id) == [2, 3, 4])
        #expect(read.newer.isEmpty, "rows above the position come from the page, not from this query")
        #expect(read.vanished == [99])
        #expect(!read.newerFailed)
        #expect(!read.vanishedFailed)
    }

    @Test("A failing delivery time query keeps the page")
    func failingNewerQueryKeepsThePage() throws {
        // The page is the read. A broken extra must not throw away a page that worked.
        let read = try database.read(
            after: 1,
            deliveredAfter: .now,
            tracked: [1, 99],
            limit: 200,
            newerQuery: { _, _, _, _ in throw NotificationDatabase.AccessError.unreadable("newer") },
            missingQuery: { snapshot, ids in try snapshot.missingRecordIDs(from: ids) }
        )
        #expect(read.page.items.map(\.id) == [2, 3, 4])
        #expect(read.newer.isEmpty, "a failed extra adds nothing")
        #expect(read.newerFailed)
        #expect(read.vanished == [99], "the other extra still runs")
        #expect(!read.vanishedFailed)
    }

    @Test("A failing vanished query keeps the page")
    func failingVanishedQueryKeepsThePage() throws {
        let since = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let read = try database.read(
            after: 1,
            deliveredAfter: since,
            tracked: [1, 99],
            limit: 200,
            newerQuery: { snapshot, recordID, date, limit in
                try snapshot.notifications(deliveredAfter: date, atOrBelow: 4, limit: limit)
            },
            missingQuery: { _, _ in throw NotificationDatabase.AccessError.unreadable("vanished") }
        )
        #expect(read.page.items.map(\.id) == [2, 3, 4])
        #expect(read.newer.map(\.id) == [2, 3, 4], "the other extra still runs")
        #expect(!read.newerFailed)
        #expect(read.vanished.isEmpty, "a failed extra drops nothing")
        #expect(read.vanishedFailed)
    }

    @Test("The vanished query does not run with nothing tracked")
    func vanishedQueryIsSkippedWhenNothingIsTracked() throws {
        let read = try database.read(
            after: 0,
            deliveredAfter: .now,
            tracked: [],
            limit: 200,
            newerQuery: { snapshot, recordID, date, limit in
                try snapshot.notifications(deliveredAfter: date, atOrBelow: recordID, limit: limit)
            },
            missingQuery: { _, _ in
                Issue.record("the vanished query must not run with an empty queue")
                return []
            }
        )
        #expect(read.page.items.count == 4)
        #expect(read.vanished.isEmpty)
        #expect(!read.vanishedFailed)
    }

    @Test("One snapshot answers every question a reopen asks")
    func oneSnapshotAnswersTheReopen() throws {
        // The watcher's reopen asks for the newest id, the parser health and a read. All
        // three come from one copy of the store.
        try database.withSnapshot { snapshot in
            #expect(try snapshot.maxRecordID() == 4)
            let health = try snapshot.health()
            #expect(health.rawRecords == 4)
            #expect(health.parsedRecords == 4)
            #expect(health.presentedRecords == 3)
            let read = try snapshot.read(after: 4, deliveredAfter: .now, tracked: [4, 99])
            #expect(read.page.items.isEmpty)
            #expect(read.vanished == [99])
        }
    }

    @Test("Permission and missing errors are read at any depth")
    func accessErrorsAreReadAtAnyDepth() {
        let posixDenied = NSError(domain: NSPOSIXErrorDomain, code: Int(EPERM))
        let cocoaDenied = NSError(
            domain: NSCocoaErrorDomain,
            code: NSFileReadUnknownError,
            userInfo: [NSUnderlyingErrorKey: posixDenied]
        )
        #expect(NotificationDatabase.isPermissionDenied(cocoaDenied))
        #expect(NotificationDatabase.isPermissionDenied(NSError(domain: NSCocoaErrorDomain, code: NSFileReadNoPermissionError)))
        #expect(!NotificationDatabase.isPermissionDenied(NSError(domain: NSCocoaErrorDomain, code: Int(EPERM))),
                "a Cocoa error whose code happens to equal EPERM is not a POSIX denial")
        #expect(NotificationDatabase.isMissingFile(NSError(domain: NSCocoaErrorDomain, code: NSFileReadNoSuchFileError)))
        #expect(!NotificationDatabase.isMissingFile(posixDenied))
    }

    @Test("A missing store is reported as missing")
    func missingStoreIsReportedAsMissing() {
        let gone = NotificationDatabase(databaseURL: directory.appendingPathComponent("nope"))
        #expect(throws: NotificationDatabase.AccessError.missing) {
            try gone.fetch(after: 0)
        }
    }

    @Test("Resolve never invents a store")
    func resolveRefusesAPathWithNoStore() throws {
        let bogus = directory.appendingPathComponent("bogus/db")
        try FileManager.default.createDirectory(
            at: bogus.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        if case .found = NotificationDatabase.resolve(candidates: [bogus]) {
            Issue.record("a missing file must not resolve to a store")
        }
    }

    // MARK: - Fixture

    private static func makeStore(at url: URL) throws {
        var handle: OpaquePointer?
        try #require(sqlite3_open(url.path, &handle) == SQLITE_OK)
        let store = try #require(handle)
        defer { sqlite3_close(store) }

        try exec(store, "CREATE TABLE app (app_id INTEGER PRIMARY KEY, identifier TEXT)")
        try exec(store, """
            CREATE TABLE record (
                rec_id INTEGER PRIMARY KEY AUTOINCREMENT,
                app_id INTEGER,
                uuid TEXT,
                data BLOB,
                delivered_date REAL,
                presented INTEGER
            )
            """)
        try exec(store, "INSERT INTO app (app_id, identifier) VALUES (1, 'com.apple.MobileSMS')")
        try exec(store, "INSERT INTO app (app_id, identifier) VALUES (2, 'com.apple.logic10')")

        try insert(
            store,
            appID: 1,
            date: 800_000_000,
            presented: 1,
            payload: ["req": ["titl": "Anna", "subt": "iMessage", "body": "See you at six"]]
        )
        // Delivered to the store but never presented: what a Focus does to a banner.
        // It is still a real notification and still reaches the island.
        try insert(
            store,
            appID: 1,
            date: 800_000_010,
            presented: 0,
            payload: ["req": ["titl": "Hidden", "body": "not shown"]]
        )
        try insert(
            store,
            appID: 2,
            date: 800_000_020,
            presented: 1,
            payload: ["req": ["titl": "Bounce finished", "body": "Song: Theme"]]
        )
        try insert(
            store,
            appID: 2,
            date: 800_000_030,
            presented: 1,
            payload: ["req": ["titl": "Another bounce", "body": "Song: Theme"]]
        )
    }

    private static func insert(
        _ store: OpaquePointer,
        appID: Int64,
        date: Double,
        presented: Int,
        payload: [String: Any]
    ) throws {
        let data = try PropertyListSerialization.data(fromPropertyList: payload, format: .binary, options: 0)
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        let sql = "INSERT INTO record (app_id, uuid, data, delivered_date, presented) VALUES (?, ?, ?, ?, ?)"
        try #require(sqlite3_prepare_v2(store, sql, -1, &statement, nil) == SQLITE_OK)
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        sqlite3_bind_int64(statement, 1, appID)
        sqlite3_bind_text(statement, 2, "uuid-\(date)", -1, transient)
        _ = data.withUnsafeBytes { buffer in
            sqlite3_bind_blob(statement, 3, buffer.baseAddress, Int32(data.count), transient)
        }
        sqlite3_bind_double(statement, 4, date)
        sqlite3_bind_int(statement, 5, Int32(presented))
        try #require(sqlite3_step(statement) == SQLITE_DONE)
    }

    private static func exec(_ store: OpaquePointer, _ sql: String) throws {
        var message: UnsafeMutablePointer<CChar>?
        guard sqlite3_exec(store, sql, nil, nil, &message) == SQLITE_OK else {
            let text = message.map { String(cString: $0) } ?? "unknown"
            sqlite3_free(message)
            throw NSError(domain: "fixture", code: 1, userInfo: [NSLocalizedDescriptionKey: text])
        }
    }

    @Test("A row with a reused id at or below the position is still found")
    func reusedIdBelowThePositionIsFound() throws {
        // The reader has passed id 4, and a row it never saw is delivered later with a
        // lower id. The page cannot reach it, so the delivery time query has to.
        let since = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let read = try database.read(after: 4, deliveredAfter: since, tracked: [])
        #expect(read.page.items.isEmpty)
        #expect(read.newer.map(\.id) == [2, 3, 4])
    }

    @Test("A row above the position is decoded once, by the page")
    func rowsAbovePositionAreNotDecodedTwice() throws {
        let since = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let read = try database.read(after: 1, deliveredAfter: since, tracked: [])
        #expect(read.page.items.map(\.id) == [2, 3, 4])
        #expect(read.newer.isEmpty)
    }
}
