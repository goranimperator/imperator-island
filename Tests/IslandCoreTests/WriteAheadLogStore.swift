import Foundation
import SQLite3
import Testing
@testable import IslandCore

/// A store the way the daemon keeps it: in WAL mode, with the writing connection left open.
/// The newest rows are then in `db-wal` and not in `db`, which the plain fixtures cannot show.
final class WriteAheadLogStore {
    let folder: URL
    let url: URL
    private var handle: OpaquePointer?

    init() throws {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("IslandWALTests-\(UUID().uuidString)", isDirectory: true)
        url = folder.appendingPathComponent("db")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try open()
        try exec("CREATE TABLE app (app_id INTEGER PRIMARY KEY, identifier TEXT)")
        try exec("CREATE TABLE record (rec_id INTEGER PRIMARY KEY, app_id INTEGER, data BLOB, delivered_date REAL, presented INTEGER)")
        try exec("INSERT INTO app VALUES (1, 'com.apple.MobileSMS')")
    }

    deinit {
        sqlite3_close(handle)
        try? FileManager.default.removeItem(at: folder)
    }

    func open() throws {
        try #require(sqlite3_open(url.path, &handle) == SQLITE_OK)
        try exec("PRAGMA journal_mode=WAL")
    }

    func close() {
        sqlite3_close(handle)
        handle = nil
    }

    /// One transaction per row, which is how the daemon writes them.
    func insert(_ ids: ClosedRange<Int64>, deliveredFrom start: Int64 = 800_000_000) throws {
        for id in ids {
            let payload: [String: Any] = ["req": ["titl": "Title \(id)", "body": "Body \(id)"]]
            let data = try PropertyListSerialization.data(fromPropertyList: payload, format: .binary, options: 0)
            let blob = data.map { String(format: "%02x", $0) }.joined()
            try exec("INSERT INTO record VALUES (\(id), 1, x'\(blob)', \(start + id), 1)")
        }
    }

    /// Moves every row from the log into `db` and empties the log.
    func checkpoint() throws {
        try exec("PRAGMA wal_checkpoint(TRUNCATE)")
    }

    /// The rows as the writing connection sees them.
    func ids() throws -> [Int64] {
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        try #require(sqlite3_prepare_v2(handle, "SELECT rec_id FROM record ORDER BY rec_id", -1, &statement, nil) == SQLITE_OK)
        var ids: [Int64] = []
        while sqlite3_step(statement) == SQLITE_ROW { ids.append(sqlite3_column_int64(statement, 0)) }
        return ids
    }

    func exec(_ sql: String) throws {
        var message: UnsafeMutablePointer<CChar>?
        defer { sqlite3_free(message) }
        guard sqlite3_exec(handle, sql, nil, nil, &message) == SQLITE_OK else {
            throw NSError(domain: "fixture", code: 1, userInfo: [
                NSLocalizedDescriptionKey: message.map { String(cString: $0) } ?? "unknown"
            ])
        }
    }
}
