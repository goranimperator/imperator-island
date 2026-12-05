import Foundation

/// The one rule the cursor has to obey, kept out of the reader so it can be tested
/// without a live store: it may never point past the newest row, and it is zero for
/// an empty store instead of the last value it held.
public enum CursorPolicy {
    /// Pulls a cursor back inside the store. A store that was cleared, or rotated by
    /// the system, has a lower newest row than the cursor remembers, and a cursor left
    /// above it would skip every notification that arrives afterwards.
    public static func clamp(_ cursor: Int64, newest: Int64?) -> Int64 {
        guard let newest, newest > 0 else { return 0 }
        return min(max(0, cursor), newest)
    }

    /// Where a fresh run starts. Resuming from the stored cursor is what lets a
    /// notification that lands while the app is closed still reach the island, and it
    /// is exact: rows the island already showed are not shown again after a restart.
    /// The cap only bites after a long gap, since holding a week of missed rows makes
    /// no sense when the queue holds twenty; those ids are then the newest ones.
    public static func resume(stored: Int64?, newest: Int64, replayLimit: Int64 = 20) -> Int64 {
        guard newest > 0 else { return 0 }
        let base = stored ?? newest
        let floor = max(0, newest - replayLimit)
        return clamp(max(base, floor), newest: newest)
    }
}
