import Foundation
import SQLite3
import Testing
@testable import IslandCore

/// Clear all deletes the notification rows from the live store, so it must never stop
/// half way. These run the delete against a fixture with the same tables.
@Suite("Store clearing")
final class StoreClearingTests {
    private nonisolated let directory: URL

    init() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("IslandClearTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }

    @Test("Every notification table is emptied and the app table is kept")
    func emptiesNotificationTablesOnly() throws {
        let url = try makeStore(tables: NotificationDatabase.notificationTables)
        try NotificationDatabase(databaseURL: url).deleteAllRecords()
        for table in NotificationDatabase.notificationTables {
            #expect(try count(table, in: url) == 0, "\(table) is emptied")
        }
        #expect(try count("app", in: url) == 1, "app registrations survive a clear")
    }

    @Test("A table that refuses its delete rolls every table back")
    func refusedDeleteRollsBack() throws {
        // `record` is deleted first and `displayed` third. Without one transaction the
        // record rows would already be gone when `displayed` refuses.
        let url = try makeStore(tables: NotificationDatabase.notificationTables)
        try exec(url, "CREATE TRIGGER refuse BEFORE DELETE ON displayed BEGIN SELECT RAISE(ABORT, 'refused'); END")
        #expect(throws: NotificationDatabase.AccessError.self) {
            try NotificationDatabase(databaseURL: url).deleteAllRecords()
        }
        for table in NotificationDatabase.notificationTables {
            #expect(try count(table, in: url) == 2, "\(table) keeps its rows")
        }
    }

    @Test("A companion table a later macOS drops does not fail the clear")
    func missingCompanionTableIsSkipped() throws {
        let url = try makeStore(tables: ["record", "delivered", "displayed"])
        try NotificationDatabase(databaseURL: url).deleteAllRecords()
        #expect(try count("record", in: url) == 0)
        #expect(try count("displayed", in: url) == 0)
    }

    @Test("A store without the record table is left untouched")
    func storeWithoutRecordIsUntouched() throws {
        let url = try makeStore(tables: ["delivered", "displayed", "requests"])
        #expect(throws: NotificationDatabase.AccessError.self) {
            try NotificationDatabase(databaseURL: url).deleteAllRecords()
        }
        #expect(try count("delivered", in: url) == 2)
    }

    // MARK: - Fixture

    private func makeStore(tables: [String]) throws -> URL {
        let url = directory.appendingPathComponent("db-\(UUID().uuidString)")
        try exec(url, "CREATE TABLE app (app_id INTEGER PRIMARY KEY, identifier TEXT)")
        try exec(url, "INSERT INTO app (identifier) VALUES ('com.apple.MobileSMS')")
        for table in tables {
            try exec(url, "CREATE TABLE \"\(table)\" (rec_id INTEGER PRIMARY KEY, data BLOB)")
            try exec(url, "INSERT INTO \"\(table)\" (data) VALUES (x'00'), (x'01')")
        }
        return url
    }

    private func exec(_ url: URL, _ sql: String) throws {
        var handle: OpaquePointer?
        try #require(sqlite3_open(url.path, &handle) == SQLITE_OK)
        let store = try #require(handle)
        defer { sqlite3_close(store) }
        var message: UnsafeMutablePointer<CChar>?
        guard sqlite3_exec(store, sql, nil, nil, &message) == SQLITE_OK else {
            let text = message.map { String(cString: $0) } ?? "unknown"
            sqlite3_free(message)
            throw NSError(domain: "fixture", code: 1, userInfo: [NSLocalizedDescriptionKey: text])
        }
    }

    private func count(_ table: String, in url: URL) throws -> Int {
        var handle: OpaquePointer?
        try #require(sqlite3_open(url.path, &handle) == SQLITE_OK)
        let store = try #require(handle)
        defer { sqlite3_close(store) }
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        try #require(sqlite3_prepare_v2(store, "SELECT COUNT(*) FROM \"\(table)\"", -1, &statement, nil) == SQLITE_OK)
        try #require(sqlite3_step(statement) == SQLITE_ROW)
        return Int(sqlite3_column_int64(statement, 0))
    }
}
