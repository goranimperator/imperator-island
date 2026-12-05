import Foundation

/// The record ids the island is showing or holding in its queue, readable from the
/// store queue. The model lives on the main actor, and the reader must never touch it
/// from its own queue, so the ids are published here instead.
nonisolated final class RecordIDBox: @unchecked Sendable {
    private let lock = NSLock()
    private var ids: [Int64] = []

    func set(_ newIDs: [Int64]) {
        lock.lock()
        ids = newIDs
        lock.unlock()
    }

    func current() -> [Int64] {
        lock.lock()
        defer { lock.unlock() }
        return ids
    }
}
