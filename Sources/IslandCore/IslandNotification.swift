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
    /// Where a click goes inside the sending app, nil when the row does not say.
    public let link: URL?
    /// The id of the same notification in Notification Center, nil for one the app made up.
    public let centerID: UUID?

    public init(
        id: Int64,
        bundleIdentifier: String,
        title: String,
        subtitle: String,
        body: String,
        deliveredAt: Date,
        link: URL? = nil,
        centerID: UUID? = nil
    ) {
        self.id = id
        self.bundleIdentifier = bundleIdentifier
        self.title = title
        self.subtitle = subtitle
        self.body = body
        self.deliveredAt = deliveredAt
        self.link = link
        self.centerID = centerID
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

    /// The text of a banner, split the way the iPhone splits it: a bold headline, then up
    /// to two lines of text under it. With no title the subtitle takes the headline, so a
    /// sender that only fills the subtitle still gets a bold first line.
    public var lines: BannerLines {
        if !title.isEmpty {
            return BannerLines(headline: title, subline: subtitle, body: body)
        }
        return BannerLines(headline: subtitle, subline: "", body: body)
    }
}

public struct BannerLines: Equatable, Sendable {
    public let headline: String
    public let subline: String
    public let body: String

    public init(headline: String, subline: String, body: String) {
        self.headline = headline
        self.subline = subline
        self.body = body
    }

    /// What goes under the headline: the subtitle and the body as one run of text, so
    /// two lines are used whenever there is enough to fill them and one when not.
    public var detail: String {
        [subline, body]
            .map { NotificationText.summary($0) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}

/// The age label in the corner of a banner, in the short form iOS uses.
public enum RelativeAge {
    public static func label(from date: Date, now: Date = .now) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(date)))
        switch seconds {
        case ..<60: return "now"
        case ..<3600: return "\(seconds / 60)m ago"
        case ..<86_400: return "\(seconds / 3600)h ago"
        default: return "\(seconds / 86_400)d ago"
        }
    }
}

/// What macOS itself shows, and therefore what the island shows.
///
/// A temporary banner draws a title of at most two lines and a body of at most
/// four, then cuts the rest. The island cuts the headline to one line, the text under
/// it to two in a banner and one in a list row.
enum NotificationText {
    /// Caps that only stop a pathological string from being measured and laid out.
    /// The visible cut is the line limit in the views, which ends the text with an
    /// ellipsis, so these sit far above what a banner can show.
    static let collapsedTitleCharacters = 160
    static let collapsedBodyCharacters = 300

    /// Puts the lines after each other, one space apart, and cuts at a character budget, so a
    /// banner is never asked to lay out a runaway string. Ends with an ellipsis like the system.
    static func summary(_ text: String, limit: Int = collapsedBodyCharacters) -> String {
        let flat = text
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        guard flat.count > limit else { return flat }
        let cut = flat.index(flat.startIndex, offsetBy: limit)
        return flat[..<cut].trimmingCharacters(in: .whitespaces) + "\u{2026}"
    }

    static func clippedTitle(_ text: String) -> String {
        summary(text, limit: collapsedTitleCharacters)
    }
}
