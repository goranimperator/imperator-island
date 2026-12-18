import Foundation
import SQLite3

/// Reads delivered notifications out of the store the system notification daemon
/// writes. macOS has no public API for observing other apps' notifications, so the
/// store is the only supported-by-observation route.
///
/// The store is read into memory before it is opened. Reason: it is SQLite in WAL mode and
/// the daemon holds it open, so a reader that opened the original would either take locks
/// it has no right to take or miss the newest frames still sitting in `db-wal`. The copy
/// sees both files and touches neither. It is never written to disk: only an app with Full
/// Disk Access can read the store, and a copy in a temporary folder has no such guard.
public struct NotificationDatabase: Sendable {
    public enum AccessError: Error, Equatable {
        case permissionDenied
        case missing
        case unreadable(String)
    }

    /// macOS 15 and later keep the store in a group container, and that is the only
    /// shape this app can run on: its deployment target is macOS 27. The older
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
                if isPermissionDenied(error) { return .permissionDenied(parent) }
                continue
            }
        }
        return .missing
    }

    /// The tables that hold delivered notifications and their state. Everything else in
    /// the store is configuration and must survive a clear.
    static let notificationTables = ["record", "delivered", "displayed", "requests"]

    public let databaseURL: URL
    /// How one store file is read. A test replaces it to let the daemon write halfway.
    private let readFile: @Sendable (URL) throws -> Data
    /// The last copy of `db` that was read whole, so a read after a write to the log only
    /// has to read the log.
    private let imageCache = StoreImageCache()

    /// How many whole copies of `db` were read from disk and kept. For tests.
    var databaseReads: Int { imageCache.reads }

    public init(databaseURL: URL) {
        self.init(databaseURL: databaseURL) { try Data(contentsOf: $0) }
    }

    init(databaseURL: URL, readFile: @escaping @Sendable (URL) throws -> Data) {
        self.databaseURL = databaseURL
        self.readFile = readFile
    }

    // MARK: - Snapshot

    /// One open copy of the store. Every question asked of it goes to the same copy, so
    /// a read costs one copy of the files and one look at the schema however many
    /// questions it asks. Valid only inside the `withSnapshot` closure that made it: the
    /// copy is gone when that closure returns.
    public struct Snapshot {
        let store: OpaquePointer
        /// Whether `record` has the `presented` column. Asked once per snapshot instead
        /// of once per query.
        let hasPresented: Bool

        init(store: OpaquePointer) {
            self.store = store
            self.hasPresented = NotificationDatabase.hasColumn(store, table: "record", column: "presented")
        }

        /// Highest `rec_id` currently stored. Used on first launch so the app starts
        /// with an empty island instead of replaying history.
        public func maxRecordID() throws -> Int64 {
            let statement = try prepare("SELECT MAX(rec_id) FROM record")
            defer { sqlite3_finalize(statement) }
            guard try nextRow(statement) else { return 0 }
            return sqlite3_column_int64(statement, 0)
        }

        /// How many rows the store holds right now. Clear all reads this back instead of
        /// assuming the deletion worked, so the button can say the truth.
        public func recordCount() throws -> Int {
            let statement = try prepare("SELECT COUNT(*) FROM record")
            defer { sqlite3_finalize(statement) }
            guard try nextRow(statement) else { return 0 }
            return Int(sqlite3_column_int64(statement, 0))
        }

        /// Table names with their row counts. Read only, for seeing what a clear would
        /// touch before it touches it.
        public func schemaSummary() throws -> [(table: String, rows: Int)] {
            try NotificationDatabase.tableNames(in: store).map { table in
                var statement: OpaquePointer?
                defer { sqlite3_finalize(statement) }
                guard sqlite3_prepare_v2(store, "SELECT COUNT(*) FROM \"\(table)\"", -1, &statement, nil) == SQLITE_OK,
                      sqlite3_step(statement) == SQLITE_ROW else { return (table, -1) }
                return (table, Int(sqlite3_column_int64(statement, 0)))
            }
        }

        /// Everything newer than `recordID`, oldest first. The cursor is the primary
        /// key and not the timestamp: several notifications can share a delivery
        /// second, and a timestamp cursor would drop all but one of them.
        public func page(after recordID: Int64, limit: Int = PageBacklog.limit) throws -> Page {
            let statement = try prepare("""
                SELECT r.rec_id, r.data, r.delivered_date, a.identifier, \(presentedColumn)
                FROM record r LEFT JOIN app a ON a.app_id = r.app_id
                WHERE r.rec_id > ? AND r.data IS NOT NULL
                ORDER BY r.rec_id ASC LIMIT ?
                """)
            defer { sqlite3_finalize(statement) }
            sqlite3_bind_int64(statement, 1, recordID)
            sqlite3_bind_int(statement, 2, Int32(limit))

            var results: [IslandNotification] = []
            var rawRecords = 0
            var silenced = 0
            var newest: Int64?
            while try nextRow(statement) {
                rawRecords += 1
                let row = NotificationDatabase.notification(from: statement)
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
        /// the newest row is removed, so a row the reader has never seen can carry an id
        /// it has already passed. The delivery time is the only part of the row that
        /// always moves forward, so this is the check that catches a reused id.
        ///
        /// `recordID` keeps the answer to the rows at or below an id. The page already
        /// returns every row above the reader's position, so a row delivered after `date`
        /// with a higher id would be decoded twice; the combined read passes its position
        /// here and only asks this query for the ids the page cannot reach.
        public func notifications(
            deliveredAfter date: Date,
            atOrBelow recordID: Int64 = .max,
            limit: Int = PageBacklog.limit
        ) throws -> [IslandNotification] {
            let statement = try prepare("""
                SELECT r.rec_id, r.data, r.delivered_date, a.identifier, \(presentedColumn)
                FROM record r LEFT JOIN app a ON a.app_id = r.app_id
                WHERE r.data IS NOT NULL AND r.delivered_date > ? AND r.rec_id <= ?
                ORDER BY r.delivered_date ASC, r.rec_id ASC LIMIT ?
                """)
            defer { sqlite3_finalize(statement) }
            sqlite3_bind_double(statement, 1, date.timeIntervalSinceReferenceDate)
            sqlite3_bind_int64(statement, 2, recordID)
            sqlite3_bind_int(statement, 3, Int32(limit))
            var results: [IslandNotification] = []
            while try nextRow(statement) {
                if let notification = NotificationDatabase.notification(from: statement).notification {
                    results.append(notification)
                }
            }
            return results
        }

        /// Which of the given rows are no longer in the store. Clearing a notification in
        /// Notification Center deletes its row, and the island has to let go of entries it
        /// is still holding. Chunked so a long queue cannot build a statement with
        /// hundreds of parameters.
        public func missingRecordIDs(from ids: [Int64]) throws -> Set<Int64> {
            guard !ids.isEmpty else { return [] }
            var present = Set<Int64>()
            let chunkSize = 400
            var start = 0
            while start < ids.count {
                let slice = Array(ids[start..<min(start + chunkSize, ids.count)])
                let placeholders = Array(repeating: "?", count: slice.count).joined(separator: ",")
                let statement = try prepare("SELECT rec_id FROM record WHERE rec_id IN (\(placeholders))")
                defer { sqlite3_finalize(statement) }
                for (offset, id) in slice.enumerated() {
                    sqlite3_bind_int64(statement, Int32(offset + 1), id)
                }
                while try nextRow(statement) {
                    present.insert(sqlite3_column_int64(statement, 0))
                }
                start += chunkSize
            }
            return Set(ids).subtracting(present)
        }

        /// How well the newest records match the parser. Counts and key names only,
        /// never values, so this can be logged.
        public func health(limit: Int = 20) throws -> Health {
            let statement = try prepare(
                "SELECT data, \(presentedColumn) FROM record r WHERE data IS NOT NULL ORDER BY rec_id DESC LIMIT ?"
            )
            defer { sqlite3_finalize(statement) }
            sqlite3_bind_int(statement, 1, Int32(limit))

            var raw = 0
            var parsed = 0
            var presented = 0
            var shapes: [String] = []
            while try nextRow(statement) {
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

        /// The page above the cursor, the rows delivered after the last shown one, and
        /// which tracked rows are gone, all from this one copy.
        ///
        /// The page is the read. The other two are extras: a reused id is rare and a
        /// vanished row only removes an entry. So a failure in either extra leaves the
        /// page intact and says so in its flag, instead of throwing away a read that
        /// worked. An empty `newer` or `vanished` is the safe answer: nothing is added
        /// and nothing is dropped.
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
                newerQuery: { snapshot, recordID, date, limit in
                    try snapshot.notifications(deliveredAfter: date, atOrBelow: recordID, limit: limit)
                },
                missingQuery: { snapshot, ids in try snapshot.missingRecordIDs(from: ids) }
            )
        }

        /// The combined read with its two extras passed in, so a test can make one of
        /// them fail and see the page survive. Only the page can throw.
        func read(
            after recordID: Int64,
            deliveredAfter date: Date,
            tracked: [Int64],
            limit: Int,
            newerQuery: (Snapshot, Int64, Date, Int) throws -> [IslandNotification],
            missingQuery: (Snapshot, [Int64]) throws -> Set<Int64>
        ) throws -> Read {
            let page = try page(after: recordID, limit: limit)

            var newer: [IslandNotification] = []
            var newerFailed = false
            do {
                newer = try newerQuery(self, recordID, date, limit)
            } catch {
                newerFailed = true
            }

            var vanished: Set<Int64> = []
            var vanishedFailed = false
            if !tracked.isEmpty {
                do {
                    vanished = try missingQuery(self, tracked)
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

        private var presentedColumn: String {
            hasPresented ? "r.presented" : "1"
        }

        /// A prepared statement the caller finalizes, or the store's own error.
        private func prepare(_ sql: String) throws -> OpaquePointer {
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(store, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
                sqlite3_finalize(statement)
                throw AccessError.unreadable(String(cString: sqlite3_errmsg(store)))
            }
            return statement
        }

        private func nextRow(_ statement: OpaquePointer) throws -> Bool {
            try NotificationDatabase.nextRow(statement, in: store)
        }
    }

    /// Copies the store once and hands the copy to `body`. Ask everything a read needs
    /// inside one call: each call is one copy of the database files.
    public func withSnapshot<T>(_ body: (Snapshot) throws -> T) throws -> T {
        try withStore { store in
            try body(Snapshot(store: store))
        }
    }

    // MARK: - One question, one snapshot

    public func maxRecordID() throws -> Int64 {
        try withSnapshot { try $0.maxRecordID() }
    }

    public func recordCount() throws -> Int {
        try withSnapshot { try $0.recordCount() }
    }

    public func schemaSummary() throws -> [(table: String, rows: Int)] {
        try withSnapshot { try $0.schemaSummary() }
    }

    public func fetch(after recordID: Int64, limit: Int = 200) throws -> [IslandNotification] {
        try fetchPage(after: recordID, limit: limit).items
    }

    public func fetchPage(after recordID: Int64, limit: Int = 200) throws -> Page {
        try withSnapshot { try $0.page(after: recordID, limit: limit) }
    }

    public func notifications(deliveredAfter date: Date, limit: Int = 200) throws -> [IslandNotification] {
        try withSnapshot { try $0.notifications(deliveredAfter: date, limit: limit) }
    }

    public func missingRecordIDs(from ids: [Int64]) throws -> Set<Int64> {
        guard !ids.isEmpty else { return [] }
        return try withSnapshot { try $0.missingRecordIDs(from: ids) }
    }

    public func read(
        after recordID: Int64,
        deliveredAfter date: Date,
        tracked: [Int64],
        limit: Int = 200
    ) throws -> Read {
        try withSnapshot { try $0.read(after: recordID, deliveredAfter: date, tracked: tracked, limit: limit) }
    }

    func read(
        after recordID: Int64,
        deliveredAfter date: Date,
        tracked: [Int64],
        limit: Int,
        newerQuery: (Snapshot, Int64, Date, Int) throws -> [IslandNotification],
        missingQuery: (Snapshot, [Int64]) throws -> Set<Int64>
    ) throws -> Read {
        try withSnapshot { snapshot in
            try snapshot.read(
                after: recordID,
                deliveredAfter: date,
                tracked: tracked,
                limit: limit,
                newerQuery: newerQuery,
                missingQuery: missingQuery
            )
        }
    }

    // MARK: - Clearing

    /// Deletes every notification row in the store, all or nothing. The daemon should be
    /// stopped first; see `NotificationCenterReset` for the sequence. The write happens
    /// here, in this process, because Full Disk Access belongs to the app and not to a
    /// helper binary it launches.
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
        // bookkeeping companions, and a companion a later macOS drops is skipped instead
        // of failing the clear. A store without `record` is not the store this was
        // written for, so nothing is touched.
        let tables = Set(try Self.tableNames(in: store))
        guard tables.contains("record") else {
            throw AccessError.unreadable("the store has no record table")
        }

        // One transaction. A table that refuses its delete, or a daemon that wakes up and
        // holds the lock past the timeout, rolls every table back instead of leaving the
        // record rows gone and their companions behind. IMMEDIATE takes the write lock
        // before the first delete, so any wait for it happens up front.
        try Self.exec(store, "BEGIN IMMEDIATE")
        do {
            for table in Self.notificationTables where tables.contains(table) {
                try Self.exec(store, "DELETE FROM \"\(table)\"")
            }
            try Self.exec(store, "COMMIT")
        } catch {
            sqlite3_exec(store, "ROLLBACK", nil, nil, nil)
            throw error
        }

        // The delete lives in the write ahead log until it is checkpointed. Leaving it
        // there, or deleting the log underneath the daemon, made usernoted fail to open
        // its own store and stop persisting anything. Fold it in after the commit and
        // leave the files where SQLite expects them.
        sqlite3_exec(store, "PRAGMA wal_checkpoint(TRUNCATE);", nil, nil, nil)
    }

    // MARK: - Results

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

    /// One snapshot for a whole read. See `Snapshot.read`.
    public struct Read: Sendable {
        public let page: Page
        public let newer: [IslandNotification]
        public let vanished: Set<Int64>
        /// The delivery time query failed. The page is still good.
        public let newerFailed: Bool
        /// The vanished query failed. The page is still good.
        public let vanishedFailed: Bool
    }

    /// How well the newest records match the parser. The store format is undocumented,
    /// so this is the one signal that says a macOS release changed it instead of the
    /// island just going quiet.
    public struct Health: Sendable {
        public let rawRecords: Int
        public let parsedRecords: Int
        public let presentedRecords: Int
        public let unparsedShapes: [String]
    }

    /// One row decoded. Columns: rec_id, data, delivered_date, identifier, presented.
    /// A NULL delivery time reads as zero, which is 2001; showing the app's own clock
    /// beats showing a notification from 2001.
    private static func notification(
        from statement: OpaquePointer
    ) -> (notification: IslandNotification?, recordID: Int64, presented: Bool) {
        let recordID = sqlite3_column_int64(statement, 0)
        let presented = sqlite3_column_int(statement, 4) == 1
        let blobCount = sqlite3_column_bytes(statement, 1)
        guard blobCount > 0, let blob = sqlite3_column_blob(statement, 1) else {
            return (nil, recordID, presented)
        }
        let data = Data(bytes: blob, count: Int(blobCount))
        // One decode for the three questions asked of the row.
        guard !data.isEmpty,
              let value = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let payload = NotificationPayload.parse(value: value) else {
            return (nil, recordID, presented)
        }
        let record = value as? [String: Any] ?? [:]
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
            deliveredAt: deliveredAt,
            link: NotificationLink.find(inRecord: record, bundleIdentifier: identifier),
            centerID: NotificationCenterRows.id(inRecord: record)
        )
        return (notification.isEmpty ? nil : notification, recordID, presented)
    }

    // MARK: - Store access

    private func withStore<T>(_ body: (OpaquePointer) throws -> T) throws -> T {
        let image = try makeSnapshot()
        var handle: OpaquePointer?
        guard sqlite3_open_v2(":memory:", &handle, SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK,
              let store = handle else {
            let message = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "could not open the store"
            if let handle { sqlite3_close(handle) }
            throw AccessError.unreadable(message)
        }
        defer { sqlite3_close(store) }
        // SQLite owns this buffer from here on and frees it with the connection, also when
        // it refuses the image.
        guard !image.isEmpty, let buffer = sqlite3_malloc64(UInt64(image.count)) else {
            throw AccessError.unreadable("the store is empty")
        }
        image.copyBytes(to: UnsafeMutableRawBufferPointer(start: buffer, count: image.count))
        let flags = UInt32(SQLITE_DESERIALIZE_FREEONCLOSE | SQLITE_DESERIALIZE_READONLY)
        guard sqlite3_deserialize(
            store, "main", buffer.assumingMemoryBound(to: UInt8.self), Int64(image.count), Int64(image.count), flags
        ) == SQLITE_OK else {
            throw AccessError.unreadable(String(cString: sqlite3_errmsg(store)))
        }
        return try body(store)
    }

    /// Reads `db` and `db-wal` and returns them as one database. `db-shm` is not needed: it
    /// is an index of the log.
    ///
    /// Two files cannot be read in one step. If the daemon moves the log into `db` between
    /// the two, the result is a store without its newest rows, and those rows would count as
    /// cleared. So the files are looked at before and after, and a copy that was written into
    /// is made again.
    private func makeSnapshot() throws -> Data {
        let log = URL(fileURLWithPath: databaseURL.path + "-wal")
        do {
            for _ in 0..<Self.copyAttempts {
                let before = StoreSignature(of: databaseURL)
                let kept = before.flatMap { imageCache.image(for: $0.database) }
                let copied = Result {
                    let database = try kept ?? readFile(databaseURL)
                    let hasLog = FileManager.default.fileExists(atPath: log.path)
                    return (database, hasLog ? try readFile(log) : Data())
                }
                if before == StoreSignature(of: databaseURL) {
                    let (database, frames) = try copied.get()
                    // Kept only after the files held still, so the copy is one that was
                    // whole at that signature.
                    if kept == nil, let before { imageCache.keep(database, for: before.database) }
                    return WriteAheadLog.apply(frames, to: database)
                }
            }
            imageCache.drop()
            throw AccessError.unreadable("the store was written to during every copy")
        } catch {
            throw error as? AccessError ?? Self.mapCopyError(error)
        }
    }

    /// Earlier builds copied the store to a temporary folder for each read, and left
    /// the copy there when they were killed halfway. It holds the text of notifications, so
    /// it is deleted.
    public static func removeOldCopies(in folder: URL = FileManager.default.temporaryDirectory) {
        try? FileManager.default.removeItem(at: folder.appendingPathComponent("ImperatorIslandStore", isDirectory: true))
    }

    private static let copyAttempts = 5

    /// A copy fails in Cocoa terms, not POSIX ones: no such file arrives as 260 and no
    /// permission as 257, with the POSIX code tucked underneath. "Missing" and "denied"
    /// must not be reported as each other.
    private static func mapCopyError(_ error: Error) -> AccessError {
        if isPermissionDenied(error) { return .permissionDenied }
        if isMissingFile(error) { return .missing }
        return .unreadable((error as NSError).localizedDescription)
    }

    /// No permission, read in both the Cocoa and the POSIX vocabulary, at any depth of
    /// underlying errors. Shared by `resolve` and the copy, which used to keep two
    /// lists of the same codes.
    static func isPermissionDenied(_ error: Error) -> Bool {
        let error = error as NSError
        switch error.domain {
        case NSCocoaErrorDomain where error.code == NSFileReadNoPermissionError:
            return true
        case NSPOSIXErrorDomain where error.code == Int(EPERM) || error.code == Int(EACCES):
            return true
        default:
            guard let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError else { return false }
            return isPermissionDenied(underlying)
        }
    }

    static func isMissingFile(_ error: Error) -> Bool {
        let error = error as NSError
        switch error.domain {
        case NSCocoaErrorDomain where error.code == NSFileReadNoSuchFileError || error.code == NSFileNoSuchFileError:
            return true
        case NSPOSIXErrorDomain where error.code == Int(ENOENT):
            return true
        default:
            guard let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError else { return false }
            return isMissingFile(underlying)
        }
    }

    /// Moves to the next row, false at the end. Anything else is an error and must not pass
    /// for the end: a query that stopped early would report every row it did not reach as
    /// gone.
    private static func nextRow(_ statement: OpaquePointer?, in store: OpaquePointer) throws -> Bool {
        switch sqlite3_step(statement) {
        case SQLITE_ROW: return true
        case SQLITE_DONE: return false
        default: throw AccessError.unreadable(String(cString: sqlite3_errmsg(store)))
        }
    }

    private static func tableNames(in store: OpaquePointer) throws -> [String] {
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        let sql = "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'"
        guard sqlite3_prepare_v2(store, sql, -1, &statement, nil) == SQLITE_OK else {
            throw AccessError.unreadable(String(cString: sqlite3_errmsg(store)))
        }
        var names: [String] = []
        while try nextRow(statement, in: store) {
            if let name = sqlite3_column_text(statement, 0) { names.append(String(cString: name)) }
        }
        return names
    }

    private static func exec(_ store: OpaquePointer, _ sql: String) throws {
        guard sqlite3_exec(store, sql, nil, nil, nil) == SQLITE_OK else {
            throw AccessError.unreadable(String(cString: sqlite3_errmsg(store)))
        }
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
