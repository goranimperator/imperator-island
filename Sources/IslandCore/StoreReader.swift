import Foundation

/// The rules of the reader: where a run starts, what is new, what is gone, and when a quiet
/// store is really a reader that died.
///
/// It reads when it is told to and answers with an `Outcome`. The queue it runs on, the file
/// watcher, the log and the way to the main actor belong to `NotificationWatcher`.
public struct StoreReader {
    public enum State: Equatable, Sendable {
        case starting
        case reading(Int)
        case permissionDenied(String)
        case missing
        case failed(String)

        public var isReady: Bool {
            switch self {
            case .reading: return true
            case .starting, .permissionDenied, .missing, .failed: return false
            }
        }

        /// What an empty list has to say instead of "No notifications".
        public var problem: String? {
            switch self {
            case .reading, .starting: return nil
            case .permissionDenied, .missing: return sentence
            case .failed: return "Notifications cannot be read"
            }
        }

        public var sentence: String {
            switch self {
            case .starting:
                return "Looking for the notification store"
            case .reading(let count):
                return count == 1 ? "1 notification read" : "\(count) notifications read"
            case .permissionDenied:
                return "Full Disk Access is off"
            case .missing:
                return "No notification store on this Mac"
            case .failed(let message):
                return message
            }
        }
    }

    /// What one read found, and what is left to do about it.
    public struct Outcome: Sendable {
        /// The new state. Nil when it is the one that was already reported.
        public var state: State?
        /// Rows the island holds that left the store. They go before `fresh` arrives.
        public var vanished: Set<Int64> = []
        /// What is new, oldest first.
        public var fresh: [IslandNotification] = []
        /// Every held row looks gone. Read again in a second to be sure.
        public var recheck = false
        /// The page was full, so more rows are waiting.
        public var readOn = false
        /// The read failed. The store has to be found again.
        public var startsOver = false
        /// What the store answered, and the row it was asked to go on from. For the log.
        public var read: NotificationDatabase.Read?
        public var position: Int64 = 0
        /// Set once per launch, and once more if a read finds rows the parser cannot read.
        public var health: NotificationDatabase.Health?

        public var copiedStore: Bool { read != nil || startsOver }
    }

    /// What the store files say from the outside, without a copy.
    public enum Look: Equatable, Sendable {
        case noStore
        /// The files are gone: the store was replaced or removed under the reader.
        case gone
        case changed
        case quiet
    }

    /// A reader that has not read successfully in this long is treated as dead, not
    /// as a quiet store. Re-arming costs nothing when nothing was wrong.
    static let staleLimit: Duration = .seconds(60)
    /// A re-arm while the store is genuinely unreachable would otherwise repeat every
    /// minute for as long as the denial lasts.
    static let rearmCooldown: Duration = .seconds(300)
    static let retryPause: Duration = .seconds(3)

    private let locate: () -> NotificationDatabase.Location
    private let load: () -> (recordID: Int64?, deliveredAt: Date?)
    private let save: (ResumePoint) -> Void

    private var database: NotificationDatabase?
    private var state: State?
    private var cursor: Int64 = -1
    /// Set only by `resync`, consumed by the next open of the store.
    private var ignoreStoredCursor = false
    private var readCount = 0
    /// The delivery time of the newest notification handed out, kept between runs with the
    /// cursor. A record id can be reused after the table empties, so this, and not the id,
    /// is what says a row is new.
    private var lastPresentedAt = Date.now
    /// The highest id passed so far, and the last delivery time shown when the ids last
    /// started over. The cursor goes down with the store and this does not: a row that lies
    /// before it both by id and by time is history that a restarted daemon writes back.
    private var history = ResumePoint(recordID: 0, deliveredAt: .distantPast)
    /// The saved time has been read. A reopen in the same run goes on from its own.
    private var resumed = false
    private var lastSignature: StoreSignature?
    private var loggedShapeGap = false
    private var loggedHealth = false
    private var vanishedGuard = VanishedGuard()

    // A clock that stands still while the Mac sleeps: a night is not a minute without a read.
    private var retryAt: SuspendingClock.Instant?
    private var lastSuccessAt = SuspendingClock.now
    private var lastRearmAt: SuspendingClock.Instant?

    /// `load` and `save` keep the position between runs.
    public init(
        locate: @escaping () -> NotificationDatabase.Location = { NotificationDatabase.resolve() },
        load: @escaping () -> (recordID: Int64?, deliveredAt: Date?),
        save: @escaping (ResumePoint) -> Void
    ) {
        self.locate = locate
        self.load = load
        self.save = save
    }

    public var hasStore: Bool { database != nil }

    /// The store cannot be read for want of access or because it is not there. Nothing is
    /// wrong with the reader then, so it neither rearms nor polls fast.
    public var accessProblem: Bool {
        switch state {
        case .permissionDenied, .missing: return true
        default: return false
        }
    }

    // MARK: - Starting over

    /// Lets go of the store. The next read finds it again and goes on from the saved position.
    public mutating func reset() {
        database = nil
        cursor = -1
        lastSignature = nil
        state = nil
        retryAt = nil
    }

    /// After the restart that emptied the store. The saved cursor counts rows that are gone, so
    /// the next open starts at the store's own newest row, like a first run.
    public mutating func resync() {
        database = nil
        cursor = -1
        lastSignature = nil
        ignoreStoredCursor = true
    }

    /// The next read copies the store, also when it did not change.
    public mutating func forgetSignature() {
        lastSignature = nil
    }

    // MARK: - Without a copy

    /// One `stat` per file, nothing more. Asking the store for its newest row id would copy
    /// the database and its write ahead log, which is the most expensive thing this app can
    /// do and does not need to happen when nothing was written. The signature is the same one
    /// the read itself checks, so a change is seen here and then confirmed there.
    public mutating func look(now: SuspendingClock.Instant = SuspendingClock.now) -> Look {
        guard let database else { return .noStore }
        guard let signature = StoreSignature(of: database.databaseURL) else {
            reset()
            return .gone
        }
        guard signature == lastSignature else { return .changed }
        // Readable and quiet, which is a healthy check and not a stall.
        lastSuccessAt = now
        return .quiet
    }

    /// How long the reader has been without a good read, when that is long enough to build it
    /// again. Asking counts as rearming, so the next answer waits out the cooldown.
    public mutating func staleFor(now: SuspendingClock.Instant = SuspendingClock.now) -> Duration? {
        guard !accessProblem else { return nil }
        let silence = lastSuccessAt.duration(to: now)
        guard silence > Self.staleLimit else { return nil }
        if let lastRearmAt, lastRearmAt.duration(to: now) <= Self.rearmCooldown { return nil }
        lastRearmAt = now
        return silence
    }

    // MARK: - Reading

    /// `tracked` is asked for the rows the island is holding, just before the store is copied.
    public mutating func read(
        force: Bool = false,
        tracked: () -> [Int64] = { [] },
        now: SuspendingClock.Instant = SuspendingClock.now
    ) -> Outcome {
        if let retryAt, now < retryAt { return Outcome() }

        // A store found now is opened inside the same snapshot as the read below: the
        // newest row id, the parser health and the read all come from one copy.
        var opening: NotificationDatabase?
        if database == nil {
            switch locate() {
            case .found(let found):
                opening = found
            case .permissionDenied(let path):
                retryAt = now + Self.retryPause
                return Outcome(state: change(to: .permissionDenied(path)))
            case .missing:
                retryAt = now + Self.retryPause
                return Outcome(state: change(to: .missing))
            }
        }

        guard let store = database ?? opening else { return Outcome() }
        let signature = StoreSignature(of: store.databaseURL)
        if opening == nil, !force, let signature, signature == lastSignature {
            lastSuccessAt = now
            return Outcome()
        }
        lastSignature = signature

        do {
            let held = tracked()
            var outcome = Outcome()
            let read = try store.withSnapshot { snapshot in
                if opening != nil { try start(in: snapshot) }
                outcome.position = cursor
                let read = try snapshot.read(
                    after: cursor, history: history, deliveredAfter: lastPresentedAt, tracked: held
                )
                // Key names only: what tells a parser that does not match this macOS release
                // from a store that really holds nothing.
                let gap = read.page.rawRecords > read.page.items.count + read.page.oldRecords && !loggedShapeGap
                if (opening != nil && !loggedHealth) || gap {
                    outcome.health = try? snapshot.health()
                    loggedHealth = true
                    if gap { loggedShapeGap = true }
                }
                return read
            }
            if let opening {
                database = opening
                retryAt = nil
            }
            lastSuccessAt = now
            outcome.read = read

            // The cursor moves past rows that were silenced or cannot be read, or they would be
            // read again every time.
            //
            // The saved position never goes down: when the notification daemon restarts, the
            // store is briefly empty and then gets its history back, and a run that starts from
            // zero would show all of it as new.
            let shownUntil = lastPresentedAt
            if let newest = read.page.newestRecordID { cursor = newest }
            history.recordID = max(history.recordID, cursor)

            // `newer` is asked for on every read, not only when the page came back empty:
            // a row above the cursor would move the cursor along and hide a reused row
            // below it for good. A record id is reused when the newest row is removed,
            // so the delivered time is the only column that always moves forward.
            outcome.fresh = read.page.items
            if !read.newer.isEmpty {
                outcome.fresh += read.newer
                outcome.fresh.sort { $0.deliveredAt < $1.deliveredAt }
            }

            let verdict = vanishedGuard.judge(vanished: read.vanished, trackedCount: held.count)
            outcome.vanished = verdict.apply
            outcome.recheck = verdict.recheck

            if PageBacklog.hasMore(rawRecords: read.page.rawRecords) {
                // The signature was taken before the page, so the next tick would call the
                // store quiet and leave the rest of the backlog unread.
                outcome.readOn = true
                lastSignature = nil
            }

            readCount += outcome.fresh.count
            for notification in outcome.fresh {
                lastPresentedAt = max(lastPresentedAt, notification.deliveredAt)
            }
            save(ResumePoint(recordID: history.recordID, deliveredAt: lastPresentedAt))
            // The newest rows are gone and their ids are given out again, as after Clear all.
            // From here the cursor finds them, in whatever order they are written.
            if read.newestRecordID < cursor {
                cursor = read.newestRecordID
                history.deliveredAt = min(shownUntil, .now)
            }
            outcome.state = change(to: .reading(readCount))
            return outcome
        } catch {
            // The reader starts over, but keeps the state it last reported: the same
            // failure every three seconds is one log line, not one per retry.
            let reported = state
            reset()
            state = reported
            retryAt = now + Self.retryPause
            return Outcome(state: change(to: Self.state(for: error, at: store.databaseURL)), startsOver: true)
        }
    }

    /// Where this run goes on from, saved at once so a crash cannot lose it.
    private mutating func start(in snapshot: NotificationDatabase.Snapshot) throws {
        let newest = try snapshot.maxRecordID()
        let saved = load()
        let start = ResumePoint.start(
            storedRecordID: ignoreStoredCursor ? nil : saved.recordID,
            storedDelivery: resumed ? lastPresentedAt : saved.deliveredAt,
            newest: newest
        )
        ignoreStoredCursor = false
        resumed = true
        cursor = start.recordID
        lastPresentedAt = start.deliveredAt
        history = ResumePoint(recordID: max(saved.recordID ?? 0, start.recordID), deliveredAt: start.deliveredAt)
        save(history)
    }

    /// The state, or nil when it is the one already reported.
    private mutating func change(to next: State) -> State? {
        guard next != state else { return nil }
        state = next
        return next
    }

    private static func state(for error: Error, at url: URL) -> State {
        switch error {
        case NotificationDatabase.AccessError.permissionDenied:
            return .permissionDenied(url.deletingLastPathComponent().fileSystemPath)
        case NotificationDatabase.AccessError.missing:
            return .missing
        case NotificationDatabase.AccessError.unreadable(let message):
            return .failed("Store unreadable: \(message)")
        default:
            return .failed(error.localizedDescription)
        }
    }
}
