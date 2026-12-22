import Synchronization

/// The record ids the island is showing or holding in its queue, readable from the
/// store queue. The model lives on the main actor, and the reader must never touch it
/// from its own queue, so the ids are published here instead.
nonisolated final class RecordIDBox: Sendable {
    private let ids = Mutex<[Int64]>([])

    func set(_ newIDs: [Int64]) {
        ids.withLock { $0 = newIDs }
    }

    func current() -> [Int64] {
        ids.withLock { $0 }
    }
}
