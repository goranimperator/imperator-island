import Foundation

/// One notification read from the Notification Center store.
public struct IslandNotification: Identifiable, Equatable, Sendable {
    /// `record.rec_id`, the monotonic cursor the reader resumes from.
    public let id: Int64
    public let bundleIdentifier: String
    public let title: String
    public let subtitle: String
    public let body: String
    public let deliveredAt: Date

    public init(
        id: Int64,
        bundleIdentifier: String,
        title: String,
        subtitle: String,
        body: String,
        deliveredAt: Date
    ) {
        self.id = id
        self.bundleIdentifier = bundleIdentifier
        self.title = title
        self.subtitle = subtitle
        self.body = body
        self.deliveredAt = deliveredAt
    }

    /// The line the collapsed pill shows under the title. macOS puts the body on
    /// its own line and truncates it, so the pill does the same.
    public var summary: String {
        if !body.isEmpty { return body }
        return subtitle
    }

    public var isEmpty: Bool {
        title.isEmpty && summary.isEmpty
    }
}

/// What macOS itself shows, and therefore what the island shows.
///
/// A temporary banner draws a title of at most two lines and a body of at most
/// four, then cuts the rest. The island applies the same limits in the expanded
/// preview, and one line per label in the collapsed pill.
public enum NotificationText {
    /// Caps that only stop a pathological string from being measured and laid out.
    /// The visible cut is the width cap in `IslandLayout`, which ends the line with an
    /// ellipsis, so these sit far above what a four hundred point pill can show.
    public static let collapsedTitleCharacters = 160
    public static let collapsedBodyCharacters = 300
    public static let previewTitleLineLimit = 2
    public static let previewBodyLineLimit = 4

    /// Flattens newlines and cuts at a character budget, so the pill can be
    /// measured without a runaway width. Ends with an ellipsis like the system.
    public static func summary(_ text: String, limit: Int = collapsedBodyCharacters) -> String {
        let flat = text
            .components(separatedBy: .newlines)
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard flat.count > limit else { return flat }
        let cut = flat.index(flat.startIndex, offsetBy: limit)
        return flat[..<cut].trimmingCharacters(in: .whitespaces) + "\u{2026}"
    }

    public static func clippedTitle(_ text: String) -> String {
        summary(text, limit: collapsedTitleCharacters)
    }
}
