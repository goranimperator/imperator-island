import Foundation
@testable import IslandCore

/// One question, one snapshot. The app asks everything a read needs of the same snapshot.
extension NotificationDatabase {
    func maxRecordID() throws -> Int64 {
        try withSnapshot { try $0.maxRecordID() }
    }

    func fetch(after recordID: Int64, limit: Int = PageBacklog.limit) throws -> [IslandNotification] {
        try fetchPage(after: recordID, limit: limit).items
    }

    func fetchPage(after recordID: Int64, limit: Int = PageBacklog.limit) throws -> Page {
        try withSnapshot { try $0.page(after: recordID, limit: limit) }
    }

    func notifications(deliveredAfter date: Date, limit: Int = PageBacklog.limit) throws -> [IslandNotification] {
        try withSnapshot { try $0.notifications(deliveredAfter: date, limit: limit) }
    }

    func missingRecordIDs(from ids: [Int64]) throws -> Set<Int64> {
        guard !ids.isEmpty else { return [] }
        return try withSnapshot { try $0.missingRecordIDs(from: ids) }
    }

    func read(
        after recordID: Int64,
        deliveredAfter date: Date,
        tracked: [Int64],
        limit: Int = PageBacklog.limit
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
}
