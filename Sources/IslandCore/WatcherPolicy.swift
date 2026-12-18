import Foundation

/// The rows macOS reports as gone are only believed once. The notification daemon is
/// briefly empty after a restart, and in that window every row the island holds looks
/// removed. A partial loss is normal (one notification cleared) and applies at once; a
/// loss of everything has to be seen twice in a row before the queue is emptied.
public struct VanishedGuard: Sendable {
    public struct Verdict: Equatable, Sendable {
        /// The ids to drop from the queue now.
        public var apply: Set<Int64>
        /// Read again soon: the loss is total and has not been confirmed yet.
        public var recheck: Bool
    }

    private var pending: Set<Int64> = []

    public init() {}

    public mutating func judge(vanished: Set<Int64>, trackedCount: Int) -> Verdict {
        guard !vanished.isEmpty else {
            pending = []
            return Verdict(apply: [], recheck: false)
        }
        guard vanished.count >= trackedCount else {
            pending = []
            return Verdict(apply: vanished, recheck: false)
        }
        if pending == vanished {
            pending = []
            return Verdict(apply: vanished, recheck: false)
        }
        pending = vanished
        return Verdict(apply: [], recheck: true)
    }
}

/// A page holds at most `limit` rows. A page that came back full means more are waiting,
/// and the store looks quiet only because the signature was taken before the page.
public enum PageBacklog {
    public static let limit = 200

    public static func hasMore(rawRecords: Int, limit: Int = PageBacklog.limit) -> Bool {
        rawRecords >= limit
    }
}

/// How the reader paces itself. Without access there is nothing to rearm and nothing to
/// find by polling fast: the grant is noticed by `checkNow`, and a slow tick is enough.
public enum WatcherPolicy {
    public static func tickSeconds(hasStore: Bool, seesEveryWrite: Bool, accessProblem: Bool) -> Int {
        if hasStore, seesEveryWrite { return 10 }
        return accessProblem ? 30 : 2
    }

    public static func shouldCheckHealth(accessProblem: Bool) -> Bool {
        !accessProblem
    }
}
