import Foundation

/// How many entries the queue holds. A glance, not an archive.
public enum QueueLimits {
    public static let maxRows = 20
}

/// The one edit the queue needs, kept out of the model so it can be tested without a
/// running app.
public enum QueueTrim {
    /// Keeps the newest rows when the queue overflows. The newest row is always kept,
    /// so an overflow can never throw away the notification that just arrived.
    public static func keepNewest<T>(_ items: [T], limit: Int = QueueLimits.maxRows) -> [T] {
        guard limit > 0 else { return [] }
        guard items.count > limit else { return items }
        return Array(items.suffix(limit))
    }
}
