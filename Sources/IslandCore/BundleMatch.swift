import Foundation

/// Decides whether an app that just became frontmost is the sender of a notification.
///
/// The exact identifier is the rule. The prefix fallback exists for senders that
/// report a sub identifier of the app that opened them, such as a web app running
/// under its host. It matches on a dot boundary in both directions, so `com.apple`
/// never swallows every Apple app, and a short identifier cannot match half the
/// system.
public enum BundleMatch {
    /// Compared case insensitively: `NSRunningApplication` reports
    /// `com.apple.ScriptEditor2` and the notification store records
    /// `com.apple.scripteditor2` for the same app.
    public static func matches(activated: String, bundleIdentifier: String) -> Bool {
        guard !activated.isEmpty, !bundleIdentifier.isEmpty else { return false }
        let left = activated.lowercased()
        let right = bundleIdentifier.lowercased()
        if left == right { return true }
        guard left.contains("."), right.contains(".") else { return false }
        return right.hasPrefix(left + ".") || left.hasPrefix(right + ".")
    }
}
