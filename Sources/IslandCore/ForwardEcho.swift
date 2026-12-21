import Foundation

/// The texts this app sent to the phone lately. A message to yourself comes back as an
/// incoming message on every device, this Mac included, so it arrives here as a Messages
/// notification. Without this it would be forwarded again, and again, for ever, and the
/// island would show the Mac's own forwarded copy.
public struct ForwardEcho: Sendable {
    /// How long a sent text can still come back.
    public static let window: TimeInterval = 300
    static let capacity = 50
    /// Below this length a notification text is too short to tell a truncated copy from
    /// another message that happens to start the same way.
    static let minimumTruncatedLength = 12

    private struct Sent {
        let text: String
        let at: Date
    }

    private var sent: [Sent] = []

    public init() {}

    public mutating func record(_ text: String, at time: Date) {
        let normalized = Self.normalize(text)
        guard !normalized.isEmpty else { return }
        sent.append(Sent(text: normalized, at: time))
        if sent.count > Self.capacity { sent.removeFirst(sent.count - Self.capacity) }
    }

    public func isEcho(_ notification: IslandNotification, at time: Date) -> Bool {
        let body = Self.normalize(notification.body)
        guard !body.isEmpty else { return false }
        return sent.contains { entry in
            guard time.timeIntervalSince(entry.at) <= Self.window else { return false }
            if entry.text == body { return true }
            // The banner may cut a long text short.
            return body.count >= Self.minimumTruncatedLength && entry.text.hasPrefix(body.trimmingEllipsis())
        }
    }

    static func normalize(_ text: String) -> String {
        text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }
}

private extension String {
    func trimmingEllipsis() -> String {
        var result = self
        while result.hasSuffix("...") { result.removeLast(3) }
        if result.hasSuffix("\u{2026}") { result.removeLast() }
        return result.trimmingCharacters(in: .whitespaces)
    }
}
