import Foundation

public enum Decision: Sendable, Equatable {
    case allow(updatedInputJSON: String?)
    case deny(message: String, interrupt: Bool)

    /// The documented PermissionRequest response body. Nothing else is ever
    /// written to the wire.
    public func responseJSON(hookEventName: String = "PermissionRequest") -> Data {
        var decision: [String: Any] = [:]
        switch self {
        case .allow(let updatedInputJSON):
            decision["behavior"] = "allow"
            if let updatedInputJSON, let data = updatedInputJSON.data(using: .utf8),
               let object = try? JSONSerialization.jsonObject(with: data) {
                decision["updatedInput"] = object
            }
        case .deny(let message, let interrupt):
            decision["behavior"] = "deny"
            decision["message"] = message
            decision["interrupt"] = interrupt
        }
        let body: [String: Any] = [
            "hookSpecificOutput": [
                "hookEventName": hookEventName,
                "decision": decision
            ]
        ]
        return (try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])) ?? Data()
    }
}

/// Holds hook connections open while the user decides in the island.
public actor DecisionBroker {
    public struct Pending: Sendable, Identifiable {
        public let id: UUID
        public var payload: HookPayload
        public var createdAt: Date
        public var dedupeKey: String?

        public init(id: UUID = UUID(), payload: HookPayload, createdAt: Date = Date(), dedupeKey: String? = nil) {
            self.id = id
            self.payload = payload
            self.createdAt = createdAt
            self.dedupeKey = dedupeKey
        }
    }

    private var pending: [UUID: Pending] = [:]
    private var continuations: [UUID: CheckedContinuation<Decision?, Never>] = [:]
    private var timeoutTasks: [UUID: Task<Void, Never>] = [:]
    private var closed: Set<UUID> = []

    public init() {}

    public func register(_ item: Pending) {
        pending[item.id] = item
    }

    public func currentPending() -> [Pending] {
        pending.values.sorted { $0.createdAt < $1.createdAt }
    }

    /// Suspends until a decision arrives, the deadline passes, or the caller is cancelled.
    /// Returns nil when no decision was made, which makes the receiver answer 204 and
    /// leaves Claude's normal prompt in place.
    public func waitForDecision(id: UUID, timeout: TimeInterval) async -> Decision? {
        if closed.contains(id) {
            return nil
        }
        let deadline = Date().addingTimeInterval(timeout)
        return await withCheckedContinuation { (continuation: CheckedContinuation<Decision?, Never>) in
            continuations[id] = continuation
            // Kept so a decision can cancel the sleeper. Without it every request
            // left a task asleep for the whole timeout, up to ten minutes, long
            // after its continuation had already been resumed.
            timeoutTasks[id] = Task { [weak self] in
                let remaining = deadline.timeIntervalSinceNow
                if remaining > 0 {
                    try? await Task.sleep(nanoseconds: UInt64(remaining * 1_000_000_000))
                }
                guard !Task.isCancelled else { return }
                await self?.timeout(id: id)
            }
        }
    }

    @discardableResult
    public func resolve(id: UUID, decision: Decision) -> Bool {
        timeoutTasks.removeValue(forKey: id)?.cancel()
        guard let continuation = continuations.removeValue(forKey: id) else {
            pending.removeValue(forKey: id)
            closed.insert(id)
            return false
        }
        pending.removeValue(forKey: id)
        closed.insert(id)
        continuation.resume(returning: decision)
        return true
    }

    public func cancel(id: UUID) {
        timeout(id: id)
    }

    private func timeout(id: UUID) {
        timeoutTasks.removeValue(forKey: id)?.cancel()
        guard let continuation = continuations.removeValue(forKey: id) else {
            pending.removeValue(forKey: id)
            return
        }
        pending.removeValue(forKey: id)
        continuation.resume(returning: nil)
    }

    public func dismissAll() {
        for id in Array(continuations.keys) {
            timeout(id: id)
        }
        pending.removeAll()
    }
}
