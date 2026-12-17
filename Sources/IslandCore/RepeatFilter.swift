import Foundation

/// Some apps post the same text twice, once for the banner and once for the list. Two in a
/// row with the same words, delivered within a moment of each other, are one notification.
///
/// The delivery times are compared, not when they were read: one read after a night's sleep
/// can hold two reminders that were hours apart.
public struct RepeatFilter: Sendable {
    public static let window: TimeInterval = 1.5

    private var last: IslandNotification?

    public init() {}

    /// Whether this one repeats the one before it.
    public mutating func isRepeat(_ notification: IslandNotification) -> Bool {
        defer { last = notification }
        guard let last else { return false }
        return last.bundleIdentifier == notification.bundleIdentifier
            && last.title == notification.title
            && last.subtitle == notification.subtitle
            && last.body == notification.body
            && abs(last.deliveredAt.timeIntervalSince(notification.deliveredAt)) < Self.window
    }
}
