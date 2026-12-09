import Foundation
import SQLite3

/// Reads delivered notifications out of the store the system notification daemon
/// writes. macOS has no public API for observing other apps' notifications, so the
/// store is the only supported-by-observation route.
///
/// The store is copied to a scratch folder before it is opened. Reason: it is
/// SQLite in WAL mode and the daemon holds it open, so a reader that opened the
/// original would either take locks it has no right to take or miss the newest
/// frames still sitting in `db-wal`. A copy sees both files and touches neither.
public struct NotificationDatabase: Sendable {
    public enum AccessError: Error, Equatable {
        case permissionDenied
        case missing
        case unreadable(String)
    }

    /// macOS 15 and later keep the store in a group container, and that is the only
    /// shape this app can run on: its deployment target is macOS 27.2. The older
    /// per-user darwin folder is not probed, so a missing store means a missing
    /// store and not a path from a release this build can never meet.
    public static var candidateURLs: [URL] {
        [
            FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Group Containers/group.com.apple.usernoted/db2", isDirectory: true)
                .appendingPathComponent("db")
        ]
    }

    public enum Location: Sendable {
        case found(NotificationDatabase)
        case permissionDenied(String)
        case missing
    }

    /// Finds the store and says why when it cannot. "No database" and "no access"
    /// are different failures and must not be reported as the same thing: one means
    /// the system moved it, the other means Full Disk Access is missing.
    public static func resolve(candidates: [URL] = candidateURLs) -> Location {
        for url in candidates {
            if FileManager.default.fileExists(atPath: url.path) {
                return .found(NotificationDatabase(databaseURL: url))
            }
            let parent = url.deletingLastPathComponent().path
            do {
                _ = try FileManager.default.contentsOfDirectory(atPath: parent)
            } catch {
                let cocoa = error as NSError
                let posix = (cocoa.userInfo[NSUnderlyingErrorKey] as? NSError)?.code
                let denied = cocoa.code == NSFileReadNoPermissionError
                    || posix == Int(EPERM)
                    || posix == Int(EACCES)
                    || cocoa.code == Int(EPERM)
                    || cocoa.code == Int(EACCES)
                if denied { return .permissionDenied(parent) }
                continue
            }
        }
        return .missing
    }

    /// The tables that hold delivered notifications and their state. Everything else in
    /// the store is configuration and must survive a clear.
    static let notificationTables = ["record", "delivered", "displayed", "requests"]

    public let databaseURL: URL

    public init(databaseURL: URL) {
        self.databaseURL = databaseURL
    }

    /// Highest `rec_id` currently stored. Used on first launch so the app starts
    /// with an empty island instead of replaying history.
    public func maxRecordID() throws -> Int64 {
        try withStore { store in
            var statement: OpaquePointer?
            defer { sqlite3_finalize(statement) }
            guard sqlite3_prepare_v2(store, "SELECT MAX(rec_id) FROM record", -1, &statement, nil) == SQLITE_OK else {
                throw AccessError.unreadable(String(cString: sqlite3_errmsg(store)))
            }
            guard sqlite3_step(statement) == SQLITE_ROW else { return 0 }
            return sqlite3_column_int64(statement, 0)
        }
    }

    /// Deletes every row in the store. Only safe while the notification daemon is
    /// stopped; see `NotificationCenterClearer` for the sequence. The write happens here,
    /// in this process, because Full Disk Access belongs to the app and not to a helper
    /// binary it launches.
    public func deleteAllRecords() throws {
        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX
        guard sqlite3_open_v2(databaseURL.path, &handle, flags, nil) == SQLITE_OK, let store = handle else {
            let message = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "could not open the store"
            if let handle { sqlite3_close(handle) }
            throw AccessError.unreadable(message)
        }
        defer { sqlite3_close(store) }
        sqlite3_busy_timeout(store, 2000)
        // Only the notification rows. `app` holds the app registrations and their
        // per app settings, `categories` the notification categories, `dbinfo` the store
        // metadata; emptying those resets per app settings and leaves usernoted unable
        // to read its own store. `record` is what the island reads, the rest are its
        // bookkeeping companions.
        for table in Self.notificationTables {
            guard sqlite3_exec(store, "DELETE FROM \"\(table)\";", nil, nil, nil) == SQLITE_OK else {
                throw AccessError.unreadable(String(cString: sqlite3_errmsg(store)))
            }
        }
        // The delete lives in the write ahead log until it is checkpointed. Leaving it
        // there, or deleting the log underneath the daemon, made usernoted fail to open
        // its own store and stop persisting anything. Fold it in and leave the files
        // where SQLite expects them.
        sqlite3_exec(store, "PRAGMA wal_checkpoint(TRUNCATE);", nil, nil, nil)
    }

    private func tableNames(in store: OpaquePointer) throws -> [String] {
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        let sql = "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'"
        guard sqlite3_prepare_v2(store, sql, -1, &statement, nil) == SQLITE_OK else {
            throw AccessError.unreadable(String(cString: sqlite3_errmsg(store)))
        }
        var names: [String] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            if let name = sqlite3_column_text(statement, 0) { names.append(String(cString: name)) }
        }
        return names
    }

    /// Table names with their row counts. Read only, for seeing what a clear would
    /// touch before it touches it.
    public func schemaSummary() throws -> [(table: String, rows: Int)] {
        try withStore { store in
            try tableNames(in: store).map { table in
                var statement: OpaquePointer?
                defer { sqlite3_finalize(statement) }
                guard sqlite3_prepare_v2(store, "SELECT COUNT(*) FROM \"\(table)\"", -1, &statement, nil) == SQLITE_OK,
                      sqlite3_step(statement) == SQLITE_ROW else { return (table, -1) }
                return (table, Int(sqlite3_column_int64(statement, 0)))
            }
        }
    }

    /// How many rows the store holds right now. Clear all reads this back instead of
    /// assuming the deletion worked, so the button can say the truth.
    public func recordCount() throws -> Int {
        try withStore { store in
            var statement: OpaquePointer?
            defer { sqlite3_finalize(statement) }
            guard sqlite3_prepare_v2(store, "SELECT COUNT(*) FROM record", -1, &statement, nil) == SQLITE_OK else {
                throw AccessError.unreadable(String(cString: sqlite3_errmsg(store)))
            }
            guard sqlite3_step(statement) == SQLITE_ROW else { return 0 }
            return Int(sqlite3_column_int64(statement, 0))
        }
    }

    /// One read of the store plus how many rows it actually contained. The gap
    /// between the two is what tells a parser problem from an empty store.
    public struct Page: Sendable {
        public let items: [IslandNotification]
        public let rawRecords: Int
        /// Rows macOS recorded but never presented, which is what a Focus mode does.
        public let silencedRecords: Int
        /// Newest row in the store, presented or not, so the cursor can move past
        /// rows that will never be shown.
        public let newestRecordID: Int64?
    }

    /// Everything newer than `recordID`, oldest first. The cursor is the primary
    /// key and not the timestamp: several notifications can share a delivery
    /// second, and a timestamp cursor would drop all but one of them.
    public func fetch(after recordID: Int64, limit: Int = 200) throws -> [IslandNotification] {
        try fetchPage(after: recordID, limit: limit).items
    }

    public func fetchPage(after recordID: Int64, limit: Int = 200) throws -> Page {
        try withStore { store in
            try Self.page(after: recordID, limit: limit, store: store)
        }
    }

    /// The page query on an open snapshot. Split out so one read can ask the store
    /// several questions without copying it once per question.
    private static func page(after recordID: Int64, limit: Int, store: OpaquePointer) throws -> Page {
        let hasPresented = hasColumn(store, table: "record", column: "presented")
        let sql = """
            SELECT r.rec_id, r.data, r.delivered_date, a.identifier, \(hasPresented ? "r.presented" : "1")
            FROM record r LEFT JOIN app a ON a.app_id = r.app_id
            WHERE r.rec_id > ? AND r.data IS NOT NULL
            ORDER BY r.rec_id ASC LIMIT ?
            """

        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(store, sql, -1, &statement, nil) == SQLITE_OK else {
            throw AccessError.unreadable(String(cString: sqlite3_errmsg(store)))
        }
        guard let statement else { return Page(items: [], rawRecords: 0, silencedRecords: 0, newestRecordID: nil) }
        sqlite3_bind_int64(statement, 1, recordID)
        sqlite3_bind_int(statement, 2, Int32(limit))

        var results: [IslandNotification] = []
        var rawRecords = 0
        var silenced = 0
        var newest: Int64?
        while sqlite3_step(statement) == SQLITE_ROW {
            rawRecords += 1
            let row = notification(from: store, statement: statement)
            newest = row.recordID
            // macOS marks a row not presented when it hid the banner, which is
            // what a Focus does. The row is still a real notification, and it is
            // shown: a silent island under a Focus reads as a broken one, and the
            // flag is also set on banners that were drawn, so it cannot be trusted
            // as a filter. The count stays for the log only.
            if !row.presented { silenced += 1 }
            guard let notification = row.notification else { continue }
            results.append(notification)
        }
        return Page(
            items: results,
            rawRecords: rawRecords,
            silencedRecords: silenced,
            newestRecordID: newest
        )
    }

    /// Rows delivered after `date`, whatever their record id. `rec_id` is reused when
    /// the newest row is removed, so a row the reader has never seen can carry an id it
    /// has already passed. The delivery time is the only part of the row that always
    /// moves forward, so this is the check that catches a reused id.
    public func notifications(deliveredAfter date: Date, limit: Int = 200) throws -> [IslandNotification] {
        try withStore { store in
            try Self.newer(deliveredAfter: date, limit: limit, store: store)
        }
    }

    static func newer(deliveredAfter date: Date, limit: Int, store: OpaquePointer) throws -> [IslandNotification] {
        let hasPresented = hasColumn(store, table: "record", column: "presented")
        let sql = """
            SELECT r.rec_id, r.data, r.delivered_date, a.identifier, \(hasPresented ? "r.presented" : "1")
            FROM record r LEFT JOIN app a ON a.app_id = r.app_id
            WHERE r.data IS NOT NULL AND r.delivered_date > ?
            ORDER BY r.delivered_date ASC, r.rec_id ASC LIMIT ?
            """
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(store, sql, -1, &statement, nil) == SQLITE_OK else {
            throw AccessError.unreadable(String(cString: sqlite3_errmsg(store)))
        }
        guard let statement else { return [] }
        sqlite3_bind_double(statement, 1, date.timeIntervalSinceReferenceDate)
        sqlite3_bind_int(statement, 2, Int32(limit))
        var results: [IslandNotification] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            if let notification = notification(from: store, statement: statement).notification {
                results.append(notification)
            }
        }
        return results
    }

    /// One snapshot for a whole read: the page above the cursor, the rows delivered
    /// after the last shown one, and which tracked rows are gone. The watcher asks all
    /// three on every read, and each question used to copy the store on its own.
    ///
    /// The page is the read. The other two are extras: a reused id is rare and a
    /// vanished row only removes an entry. So a failure in either extra leaves the
    /// page intact and says so in its flag, instead of throwing away a read that
    /// worked. An empty `newer` or `vanished` is the safe answer: nothing is added
    /// and nothing is dropped.
    public struct Read: Sendable {
        public let page: Page
        public let newer: [IslandNotification]
        public let vanished: Set<Int64>
        /// The delivery time query failed. The page is still good.
        public let newerFailed: Bool
        /// The vanished query failed. The page is still good.
        public let vanishedFailed: Bool
    }

    public func read(
        after recordID: Int64,
        deliveredAfter date: Date,
        tracked: [Int64],
        limit: Int = 200
    ) throws -> Read {
        try read(
            after: recordID,
            deliveredAfter: date,
            tracked: tracked,
            limit: limit,
            newerQuery: Self.newer,
            missingQuery: Self.missing
        )
    }

    /// The combined read with its two extras passed in, so a test can make one of
    /// them fail and see the page survive. Only the page can throw.
    func read(
        after recordID: Int64,
        deliveredAfter date: Date,
        tracked: [Int64],
        limit: Int,
        newerQuery: (Date, Int, OpaquePointer) throws -> [IslandNotification],
        missingQuery: ([Int64], OpaquePointer) throws -> Set<Int64>
    ) throws -> Read {
        try withStore { store in
            let page = try Self.page(after: recordID, limit: limit, store: store)

            var newer: [IslandNotification] = []
            var newerFailed = false
            do {
                newer = try newerQuery(date, limit, store)
            } catch {
                newerFailed = true
            }

            var vanished: Set<Int64> = []
            var vanishedFailed = false
            if !tracked.isEmpty {
                do {
                    vanished = try missingQuery(tracked, store)
                } catch {
                    vanishedFailed = true
                }
            }

            return Read(
                page: page,
                newer: newer,
                vanished: vanished,
                newerFailed: newerFailed,
                vanishedFailed: vanishedFailed
            )
        }
    }

    /// One row decoded. Columns: rec_id, data, delivered_date, identifier, presented.
    /// A NULL delivery time reads as zero, which is 2001; showing the app's own clock
    /// beats showing a notification from 2001.
    private static func notification(
        from store: OpaquePointer,
        statement: OpaquePointer
    ) -> (notification: IslandNotification?, recordID: Int64, presented: Bool) {
        let recordID = sqlite3_column_int64(statement, 0)
        let presented = sqlite3_column_int(statement, 4) == 1
        let blobCount = sqlite3_column_bytes(statement, 1)
        guard blobCount > 0, let blob = sqlite3_column_blob(statement, 1) else {
            return (nil, recordID, presented)
        }
        let data = Data(bytes: blob, count: Int(blobCount))
        guard let payload = NotificationPayload.parse(plist: data) else {
            return (nil, recordID, presented)
        }
        let delivered = sqlite3_column_double(statement, 2)
        let deliveredAt = delivered > 0
            ? Date(timeIntervalSinceReferenceDate: delivered)
            : Date.now
        let identifier = sqlite3_column_text(statement, 3).map { String(cString: $0) } ?? ""
        let notification = IslandNotification(
            id: recordID,
            bundleIdentifier: identifier,
            title: payload.title ?? "",
            subtitle: payload.subtitle ?? "",
            body: String((payload.body ?? "").prefix(4000)),
            deliveredAt: deliveredAt
        )
        return (notification.isEmpty ? nil : notification, recordID, presented)
    }

    /// How well the newest records match the parser. Counts and key names only,
    /// never values, so this can be logged. The store format is undocumented, so
    /// this is the one signal that says a macOS release changed it instead of the
    /// island just going quiet.
    public struct Health: Sendable {
        public let rawRecords: Int
        public let parsedRecords: Int
        public let presentedRecords: Int
        public let unparsedShapes: [String]
    }

    public func recordHealth(limit: Int = 20) throws -> Health {
        try withStore { store in
            var statement: OpaquePointer?
            defer { sqlite3_finalize(statement) }
            let hasPresented = Self.hasColumn(store, table: "record", column: "presented")
            let sql = hasPresented
                ? "SELECT data, presented FROM record WHERE data IS NOT NULL ORDER BY rec_id DESC LIMIT ?"
                : "SELECT data, 1 FROM record WHERE data IS NOT NULL ORDER BY rec_id DESC LIMIT ?"
            guard sqlite3_prepare_v2(store, sql, -1, &statement, nil) == SQLITE_OK else {
                throw AccessError.unreadable(String(cString: sqlite3_errmsg(store)))
            }
            sqlite3_bind_int(statement, 1, Int32(limit))

            var raw = 0
            var parsed = 0
            var presented = 0
            var shapes: [String] = []
            while sqlite3_step(statement) == SQLITE_ROW {
                raw += 1
                if sqlite3_column_int(statement, 1) == 1 { presented += 1 }
                let blobCount = sqlite3_column_bytes(statement, 0)
                guard blobCount > 0, let blob = sqlite3_column_blob(statement, 0) else { continue }
                let data = Data(bytes: blob, count: Int(blobCount))
                if NotificationPayload.parse(plist: data) != nil {
                    parsed += 1
                    continue
                }
                let shape = NotificationPayload.keyPaths(inPlist: data).joined(separator: ",")
                if !shapes.contains(shape), shapes.count < 3 { shapes.append(shape) }
            }
            return Health(
                rawRecords: raw,
                parsedRecords: parsed,
                presentedRecords: presented,
                unparsedShapes: shapes
            )
        }
    }

    /// Which of the given rows are no longer in the store. Clearing a notification in
    /// Notification Center deletes its row, and the island has to let go of entries it
    /// is still holding. One query per read, chunked so a long queue cannot build a
    /// statement with hundreds of parameters.
    public func missingRecordIDs(from ids: [Int64]) throws -> Set<Int64> {
        guard !ids.isEmpty else { return [] }
        return try withStore { store in
            try Self.missing(ids, store: store)
        }
    }

    static func missing(_ ids: [Int64], store: OpaquePointer) throws -> Set<Int64> {
        var present = Set<Int64>()
        let chunkSize = 400
        var start = 0
        while start < ids.count {
            let slice = Array(ids[start..<min(start + chunkSize, ids.count)])
            let placeholders = Array(repeating: "?", count: slice.count).joined(separator: ",")
            var statement: OpaquePointer?
            defer { sqlite3_finalize(statement) }
            let sql = "SELECT rec_id FROM record WHERE rec_id IN (\(placeholders))"
            guard sqlite3_prepare_v2(store, sql, -1, &statement, nil) == SQLITE_OK else {
                throw AccessError.unreadable(String(cString: sqlite3_errmsg(store)))
            }
            for (offset, id) in slice.enumerated() {
                sqlite3_bind_int64(statement, Int32(offset + 1), id)
            }
            while sqlite3_step(statement) == SQLITE_ROW {
                present.insert(sqlite3_column_int64(statement, 0))
            }
            start += chunkSize
        }
        return Set(ids).subtracting(present)
    }

    // MARK: - Store access

    private func withStore<T>(_ body: (OpaquePointer) throws -> T) throws -> T {
        // The snapshot is the folder, not the file: removing the file alone would
        // leave one empty folder behind per read.
        let folder = try makeSnapshot()
        defer { try? FileManager.default.removeItem(at: folder) }

        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX
        let path = folder.appendingPathComponent("db").path
        guard sqlite3_open_v2(path, &handle, flags, nil) == SQLITE_OK, let store = handle else {
            let message = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "could not open the store"
            if let handle { sqlite3_close(handle) }
            throw AccessError.unreadable(message)
        }
        defer { sqlite3_close(store) }
        sqlite3_busy_timeout(store, 500)
        return try body(store)
    }

    /// Copies `db`, `db-wal` and `db-shm` into a fresh scratch folder and returns the
    /// folder. The caller removes it, so a half written copy never outlives one read.
    private func makeSnapshot() throws -> URL {
        let manager = FileManager.default
        let folder = manager.temporaryDirectory
            .appendingPathComponent("ImperatorIslandStore", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        do {
            try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            throw AccessError.unreadable(error.localizedDescription)
        }

        let target = folder.appendingPathComponent("db")
        do {
            try manager.copyItem(at: databaseURL, to: target)
        } catch {
            // A copy that never happened must not leave its half folder behind.
            try? manager.removeItem(at: folder)
            throw Self.mapCopyError(error)
        }

        for suffix in ["-wal", "-shm"] {
            let source = URL(fileURLWithPath: databaseURL.path + suffix)
            guard manager.fileExists(atPath: source.path) else { continue }
            try? manager.copyItem(at: source, to: URL(fileURLWithPath: target.path + suffix))
        }
        return folder
    }

    /// A copy fails in Cocoa terms, not POSIX ones: no such file arrives as 260 and
    /// no permission as 257, with the POSIX code tucked underneath. Both readings are
    /// checked, because "missing" and "denied" must not be reported as each other.
    private static func mapCopyError(_ error: Error) -> AccessError {
        let cocoa = error as NSError
        if cocoa.domain == NSCocoaErrorDomain {
            switch cocoa.code {
            case NSFileReadNoPermissionError: return .permissionDenied
            case NSFileReadNoSuchFileError: return .missing
            default: break
            }
        }
        if let underlying = cocoa.userInfo[NSUnderlyingErrorKey] as? NSError,
           underlying.domain == NSPOSIXErrorDomain {
            switch underlying.code {
            case Int(EPERM), Int(EACCES): return .permissionDenied
            case Int(ENOENT): return .missing
            default: break
            }
        }
        return .unreadable(cocoa.localizedDescription)
    }

    private static func hasColumn(_ store: OpaquePointer, table: String, column: String) -> Bool {
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(store, "PRAGMA table_info(\(table))", -1, &statement, nil) == SQLITE_OK else {
            return false
        }
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let name = sqlite3_column_text(statement, 1) else { continue }
            if String(cString: name) == column { return true }
        }
        return false
    }
}
