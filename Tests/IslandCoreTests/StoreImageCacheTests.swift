import Foundation
import Testing

@testable import IslandCore

@Suite("Store image cache")
struct StoreImageCacheTests {
    private let store: WriteAheadLogStore

    init() throws {
        store = try WriteAheadLogStore()
    }

    @Test("A write to the log alone does not read db again")
    func logOnlyChange() throws {
        try store.insert(1...5)
        try store.checkpoint()
        let database = NotificationDatabase(databaseURL: store.url)
        #expect(try database.maxRecordID() == 5)
        #expect(database.databaseReads == 1)
        try store.insert(6...8)
        #expect(try database.maxRecordID() == 8)
        try store.insert(9...9)
        #expect(try database.maxRecordID() == 9)
        #expect(database.databaseReads == 1)
    }

    @Test("A checkpoint changes db, and db is read again")
    func checkpointRereads() throws {
        try store.insert(1...5)
        try store.checkpoint()
        let database = NotificationDatabase(databaseURL: store.url)
        #expect(try database.maxRecordID() == 5)
        try store.insert(6...200)
        try store.checkpoint()
        #expect(try database.maxRecordID() == 200)
        #expect(database.databaseReads == 2)
    }

    @Test("The answer is the same with and without the kept copy")
    func sameAnswer() throws {
        try store.insert(1...20)
        try store.checkpoint()
        try store.insert(21...30)
        let kept = NotificationDatabase(databaseURL: store.url)
        _ = try kept.maxRecordID()
        let fresh = NotificationDatabase(databaseURL: store.url)
        #expect(try kept.recordCount() == fresh.recordCount())
        #expect(try kept.missingRecordIDs(from: [1, 15, 30, 31]) == fresh.missingRecordIDs(from: [1, 15, 30, 31]))
    }
}
