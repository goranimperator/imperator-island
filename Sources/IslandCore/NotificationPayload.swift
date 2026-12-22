import Foundation

/// The text inside `record.data`. The store holds a binary property list whose
/// `req` dictionary carries the strings the banner drew: `titl`, `subt`, `body`.
///
/// The key names have survived several macOS releases, but the reader does not
/// depend on that: it also looks at the short spellings and accepts a flat
/// dictionary, so a shape change drops one record instead of the whole stream.
public struct NotificationPayload: Equatable, Sendable {
    public var title: String?
    public var subtitle: String?
    public var body: String?

    public init(title: String? = nil, subtitle: String? = nil, body: String? = nil) {
        self.title = title
        self.subtitle = subtitle
        self.body = body
    }

    public var hasText: Bool {
        [title, subtitle, body].contains { $0?.isEmpty == false }
    }

    /// Nothing left to look for. The rest of a record can be large.
    private var isComplete: Bool { title != nil && subtitle != nil && body != nil }

    static let titleKeys = ["titl", "title", "ti", "ttl"]
    static let subtitleKeys = ["subt", "subtitle", "su", "sub"]
    static let bodyKeys = ["body", "bo", "bd", "msg"]
    static let preferredContainers = ["req", "request"]

    public static func parse(plist data: Data) -> NotificationPayload? {
        guard !data.isEmpty else { return nil }
        guard let value = try? PropertyListSerialization.propertyList(
            from: data,
            options: [],
            format: nil
        ) else { return nil }
        return parse(value: value)
    }

    /// Dotted key paths with array markers, for diagnostics only. Values are never
    /// included, so this can be logged without putting notification text in a log.
    public static func keyPaths(inPlist data: Data, limit: Int = 60) -> [String] {
        guard let value = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) else {
            return ["unreadable"]
        }
        var paths: [String] = []
        collectPaths(value, prefix: "", depth: 0, into: &paths, limit: limit)
        return paths
    }

    private static func collectPaths(_ value: Any, prefix: String, depth: Int, into paths: inout [String], limit: Int) {
        guard depth < 5, paths.count < limit else { return }
        if let dictionary = value as? [String: Any] {
            for key in dictionary.keys.sorted() {
                let path = prefix.isEmpty ? key : "\(prefix).\(key)"
                if let child = dictionary[key], child is [String: Any] || child is [Any] {
                    collectPaths(child, prefix: path, depth: depth + 1, into: &paths, limit: limit)
                } else {
                    paths.append(path)
                }
                if paths.count >= limit { return }
            }
            return
        }
        if let array = value as? [Any] {
            for child in array {
                collectPaths(child, prefix: prefix + "[]", depth: depth + 1, into: &paths, limit: limit)
                if paths.count >= limit { return }
            }
        }
    }

    public static func parse(value: Any) -> NotificationPayload? {
        var payload = NotificationPayload()
        collect(value, into: &payload, depth: 0)
        return payload.hasText ? payload : nil
    }

    private static func collect(_ value: Any, into payload: inout NotificationPayload, depth: Int) {
        guard depth < 8, !payload.isComplete else { return }

        if let dictionary = value as? [String: Any] {
            take(dictionary, into: &payload)
            guard !payload.isComplete else { return }

            // `req` first: that is where the banner strings live when the record
            // wraps them. Everything else follows in sorted order so the walk is
            // deterministic instead of dictionary-order dependent.
            var visited: Set<String> = []
            for key in preferredContainers {
                visited.insert(key)
                if let child = dictionary[key] {
                    collect(child, into: &payload, depth: depth + 1)
                }
            }
            for key in dictionary.keys.sorted() where !visited.contains(key) {
                if let child = dictionary[key] {
                    collect(child, into: &payload, depth: depth + 1)
                }
            }
            return
        }

        if let array = value as? [Any] {
            for child in array {
                collect(child, into: &payload, depth: depth + 1)
            }
        }
    }

    private static func take(_ dictionary: [String: Any], into payload: inout NotificationPayload) {
        if payload.title == nil {
            payload.title = firstString(in: dictionary, keys: titleKeys)
        }
        if payload.subtitle == nil {
            payload.subtitle = firstString(in: dictionary, keys: subtitleKeys)
        }
        if payload.body == nil {
            payload.body = firstString(in: dictionary, keys: bodyKeys)
        }
    }

    private static func firstString(in dictionary: [String: Any], keys: [String]) -> String? {
        for key in keys {
            guard let raw = dictionary[key] as? String else { continue }
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        return nil
    }
}
