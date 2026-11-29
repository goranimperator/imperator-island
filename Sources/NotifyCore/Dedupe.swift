import Foundation

/// Drops the duplicate that Claude sends about six seconds later: the
/// PermissionRequest hook fires immediately, a `permission_prompt` Notification
/// follows once the prompt has been waiting. Eight seconds covers the observed
/// gap with margin and is short enough that a genuinely new request for the same
/// tool in the same session still shows up.
public struct DedupeWindow: Sendable {
    public let window: TimeInterval
    private var lastSeen: [String: Date] = [:]

    public init(window: TimeInterval = 8) {
        self.window = window
    }

    public static func key(sessionId: String?, toolName: String?) -> String? {
        guard let sessionId, let toolName else { return nil }
        return "\(sessionId)|\(toolName.lowercased())"
    }

    /// True when this event is a duplicate and should not create a new entry.
    public mutating func isDuplicate(key: String?, at date: Date = Date()) -> Bool {
        guard let key else { return false }
        if let previous = lastSeen[key], date.timeIntervalSince(previous) < window {
            return true
        }
        lastSeen[key] = date
        let stale = lastSeen.filter { date.timeIntervalSince($0.value) > window * 4 }
        for staleKey in stale.keys { lastSeen.removeValue(forKey: staleKey) }
        return false
    }
}
