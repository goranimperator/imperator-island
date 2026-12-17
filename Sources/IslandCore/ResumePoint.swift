import Foundation

/// Where the reader got to, kept between runs. The record id alone is not enough: ids are
/// used again once the newest row is gone, so rows that landed while the app was closed can
/// sit at or below the id it stopped at. Their delivery time is what gives them away.
public struct ResumePoint: Equatable, Sendable {
    public var recordID: Int64
    public var deliveredAt: Date

    public init(recordID: Int64, deliveredAt: Date) {
        self.recordID = recordID
        self.deliveredAt = deliveredAt
    }

    /// Where a run starts. Without a saved time only what comes from now on is new.
    public static func start(
        storedRecordID: Int64?,
        storedDelivery: Date?,
        newest: Int64,
        now: Date = .now
    ) -> ResumePoint {
        ResumePoint(
            recordID: CursorPolicy.resume(stored: storedRecordID, newest: newest),
            // A time ahead of the clock would hide every row until the clock caught up.
            deliveredAt: min(storedDelivery ?? now, now)
        )
    }
}
