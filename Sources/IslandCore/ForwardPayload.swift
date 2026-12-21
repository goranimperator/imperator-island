import Foundation

/// The text that is sent to the phone for one notification.
public enum ForwardPayload {
    /// A message of this many characters is plenty for a banner and well inside what
    /// Messages takes.
    public static let maxLength = 1000

    /// Nil when there is nothing to say: no app name to send.
    public static func text(for notification: IslandNotification, appName: String, content: ForwardContent) -> String? {
        let app = appName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !app.isEmpty else { return nil }
        let title = notification.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let subtitle = notification.subtitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = notification.body.trimmingCharacters(in: .whitespacesAndNewlines)

        let text: String
        switch content {
        case .appNameOnly:
            text = "\(app): new notification"
        case .titleOnly:
            text = title.isEmpty ? "\(app): new notification" : "\(app): \(title)"
        case .full:
            let first = title.isEmpty ? app : "\(app): \(title)"
            text = ([first] + [subtitle, body].filter { !$0.isEmpty }).joined(separator: "\n")
        }
        return cut(text)
    }

    static func cut(_ text: String) -> String {
        guard text.count > maxLength else { return text }
        return String(text.prefix(maxLength - 3)) + "..."
    }
}
