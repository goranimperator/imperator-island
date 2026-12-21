import Foundation
import IslandCore

/// Sends one iMessage to the user's own Apple Account with Messages, which is how a
/// notification reaches the iPhone: Apple's own service, nothing of ours in between.
nonisolated enum MessagesSender {
    enum Outcome: Equatable, Sendable {
        case sent
        /// The user has not allowed Imperator Island to control Messages.
        case needsPermission
        /// Messages has no iMessage account signed in.
        case noAccount
        case failed(Int)
    }

    /// `NSAppleScript` is not thread safe: every run happens on this one queue.
    private static let queue = DispatchQueue(label: AppIdentity.bundleIdentifier + ".messages", qos: .utility)

    static func send(_ text: String) async -> Outcome {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: run(text)) }
        }
    }

    private static func run(_ text: String) -> Outcome {
        guard let script = NSAppleScript(source: MessagesScript.sendSource(text: text)) else { return .failed(0) }
        var error: NSDictionary?
        script.executeAndReturnError(&error)
        guard let error else { return .sent }
        let code = error[NSAppleScript.errorNumber] as? Int ?? 0
        switch code {
        case MessagesScript.notAuthorizedError: return .needsPermission
        case MessagesScript.noAccountError: return .noAccount
        default: return .failed(code)
        }
    }
}
