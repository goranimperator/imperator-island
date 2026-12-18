import Foundation

/// The link that takes a click to the exact message, mail or session, when the row carries
/// one. macOS hands a click to the sending app itself, which no other app can do; some
/// senders also leave a link, and that works for anyone.
///
/// - `req.durl` is the click link the sender set. Messages puts `messages://open` with the
///   id of the message there. It is used for every app that sets it.
/// - Mail leaves a `message:` link in `req.usda`, the archived extra data of the request.
/// - Claude leaves the `route` of a chat there, or the `sessionId` of a Claude Code session.
///
/// The row is written by the sending app, so a link is only ever opened with that app.
public enum NotificationLink {
    public static func find(inPlist data: Data, bundleIdentifier: String) -> URL? {
        guard let record = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            return nil
        }
        return find(inRecord: record, bundleIdentifier: bundleIdentifier)
    }

    /// The same, for a row that is already decoded: a row is read once and asked three
    /// questions, not decoded three times.
    public static func find(inRecord record: [String: Any], bundleIdentifier: String) -> URL? {
        guard let request = record["req"] as? [String: Any] else { return nil }
        if let link = request["durl"] as? String, let url = appLink(link) { return url }
        guard let archive = request["usda"] as? Data else { return nil }
        switch bundleIdentifier.lowercased() {
        case "com.apple.mail":
            return strings(in: archive).lazy.filter { $0.hasPrefix("message:") }.compactMap(appLink).first
        case "com.anthropic.claudefordesktop":
            return claudeLink(in: archive)
        default:
            return nil
        }
    }

    /// A web page or a file is not a place inside the app that sent the notification.
    private static func appLink(_ text: String) -> URL? {
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased(),
              !["http", "https", "file", "javascript", "data"].contains(scheme) else { return nil }
        return url
    }

    private static func claudeLink(in archive: Data) -> URL? {
        // Only plain values are allowed out of the archive, whatever classes the row names.
        let plain = [NSDictionary.self, NSArray.self, NSString.self, NSNumber.self]
        guard let info = try? NSKeyedUnarchiver.unarchivedObject(ofClasses: plain, from: archive) as? [String: Any] else {
            return nil
        }
        if let route = info["route"] as? String, let match = route.wholeMatch(of: /\/chat\/([0-9A-Fa-f-]{36})/) {
            return URL(string: "claude://claude.ai/chat/\(match.1)")
        }
        // Cowork has sessions too, and no link to one.
        guard let session = info["sessionId"] as? String, info["route"] == nil, info["product"] as? String != "cowork" else {
            return nil
        }
        if session.wholeMatch(of: /local_[A-Za-z0-9-]{1,64}/) != nil {
            return URL(string: "claude://claude.ai/epitaxy/\(session)")
        }
        if session.wholeMatch(of: /(?:session|cse)_[A-Za-z0-9_-]{1,80}/) != nil {
            return URL(string: "claude://code/\(session)")
        }
        return nil
    }

    /// The strings of a keyed archive, in the order they were written. Read as a plain
    /// property list, so no class named in the row is ever created.
    private static func strings(in archive: Data) -> [String] {
        let root = try? PropertyListSerialization.propertyList(from: archive, format: nil) as? [String: Any]
        return (root?["$objects"] as? [Any] ?? []).compactMap { $0 as? String }
    }
}
