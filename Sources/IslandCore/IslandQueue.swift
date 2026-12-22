import Foundation

/// What the island shows, what waits behind it and what it has already shown, as plain
/// values. Every rule about what comes next lives here so it can be tested without a
/// running app; `IslandModel` owns one and turns each answer into redraws.
public struct IslandQueue: Sendable {
    public enum Phase: Sendable, Equatable {
        case hidden
        case collapsed
        case expanded
    }

    public struct Entry: Identifiable, Equatable, Sendable {
        /// What tells one notification from another. The store gives a record id to a new
        /// row once the newest one is gone, so the id alone names several notifications
        /// over a day.
        public struct ID: Hashable, Sendable {
            public let recordID: Int64
            public let deliveredAt: Date
        }

        public let id: ID
        public let notification: IslandNotification
        public let appName: String
        /// The bold first line: the notification's own, or the app's name when it sent
        /// none, cut to the title limit. Worked out once here, not on every redraw.
        public let headline: String
        /// The text under the headline, subtitle and body as one run, cut to the limits.
        public let detail: String

        /// `record.rec_id`, or a negative id for something the app made up itself, such
        /// as the test notification.
        public var recordID: Int64 { id.recordID }

        public init(notification: IslandNotification, appName: String) {
            self.id = ID(recordID: notification.id, deliveredAt: notification.deliveredAt)
            self.notification = notification
            self.appName = appName
            let lines = notification.lines
            self.headline = NotificationText.clippedTitle(lines.headline.isEmpty ? appName : lines.headline)
            self.detail = lines.detail
        }
    }

    /// Which redraws an edit asks for. `showing` is the island itself; `queue` is only
    /// what waits behind it, which must not re-measure the island or restart its
    /// countdown.
    public struct Change: OptionSet, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }

        public static let showing = Change(rawValue: 1)
        public static let queue = Change(rawValue: 2)
    }

    /// The list keeps as many shown entries as it keeps waiting ones.
    public static let historyLimit = QueueLimits.maxRows

    public private(set) var phase: Phase = .hidden
    public private(set) var current: Entry?
    /// What waits behind `current`, oldest first. While the history list is open these
    /// are the history rows it draws.
    public private(set) var queued: [Entry] = []
    /// What the island has already shown, newest first, so the menu bar gesture can
    /// open it after the pill has gone.
    public private(set) var history: [Entry] = []
    /// True while the list shows `history` instead of live rows.
    public private(set) var isHistoryList = false
    /// Live arrivals while the history list is open, or while a list fades out. They wait
    /// here, apart from the rows the list draws, and take the screen when it has closed.
    public private(set) var held: [Entry] = []
    /// The user asked for what is on screen to go, and it is on its way out. Nothing that
    /// happens to the queue meanwhile may bring it back; only opening the list does.
    public private(set) var isDismissing = false
    /// Nobody can see the screen: it is locked or asleep. Arrivals wait in the queue.
    public private(set) var isPaused = false

    public init() {}

    /// The list as drawn: what is showing, then what waits.
    public var rows: [Entry] {
        var all: [Entry] = []
        if let current { all.append(current) }
        all.append(contentsOf: queued)
        return all
    }

    /// Record ids worth checking against the store after a read: what is live, on screen or
    /// waiting. The history is what was shown, so it stays when a row leaves the store. Ids
    /// the app made up are left out, since no row ever carries them and the check would
    /// report them gone at once.
    public var trackedRecordIDs: [Int64] {
        ((isHistoryList ? [] : rows) + held).map(\.recordID).filter { $0 > 0 }
    }

    /// Notifications nobody has seen yet, for the menu bar badge: the queue behind the
    /// pill, or the live arrivals held behind an open history list. The history rows
    /// the list is drawing were seen already.
    public var pendingCount: Int {
        isHistoryList ? held.count : queued.count + held.count
    }

    /// A new notification. One at a time on screen: a burst queues up and each gets the
    /// full display time, which is what a stack of banners does too.
    public mutating func present(_ entry: Entry) -> Change {
        // The same row twice is one notification.
        let known = rows + held + history
        if known.contains(where: { $0.id == entry.id }) { return [] }
        // The same record id with another delivery time is an older row whose id the store
        // has reused, which it only does once that row is gone. A live entry goes with its
        // row; what was already shown stays in the history.
        let removal = removeLive { $0.recordID == entry.recordID }
        if isHistoryList || (isDismissing && phase == .expanded) {
            held = QueueTrim.keepNewest(held + [entry])
            return removal.change.union(.queue)
        }
        // An empty list that got its rows while the screen was locked has none of them as current.
        let isListWithRows = phase == .expanded && !queued.isEmpty
        if current != nil || removal.removedCurrent || isPaused || isListWithRows {
            // A stale row that was on screen closes first, through the same path as any
            // other close, and the new one waits its turn behind it.
            queued = QueueTrim.keepNewest(queued + [entry])
            return removal.change.union(queueChange)
        }
        current = entry
        phase = .collapsed
        return removal.change.union(.showing)
    }

    /// From the pill to the list.
    public mutating func expand() -> Change {
        guard current != nil else { return [] }
        isDismissing = false
        phase = .expanded
        return .showing
    }

    /// The menu bar gesture. Opens the list whether the pill is on screen, waiting in the
    /// queue, or already gone: with nothing live, the history opens instead, oldest
    /// first, the way the queue was read. With nothing at all the empty list opens,
    /// which answers the gesture better than a menu that ignores it.
    public mutating func showList() -> Change {
        if phase == .expanded {
            guard isDismissing else { return [] }
            // Asked for again while it fades out: it stays, with what arrived meanwhile.
            isDismissing = false
            if !isHistoryList {
                queued = QueueTrim.keepNewest(queued + held)
                held = []
            }
            return [.queue, .showing]
        }
        isDismissing = false
        var change: Change = []
        if current == nil, queued.isEmpty, !history.isEmpty {
            queued = history.reversed()
            isHistoryList = true
            held = []
        }
        guard current != nil || !queued.isEmpty else {
            phase = .expanded
            return .showing
        }
        if current == nil {
            current = queued.removeFirst()
            change.insert(.queue)
        }
        phase = .expanded
        change.insert(.showing)
        return change
    }

    /// The island starts to fade out. `dismiss` follows when it is off screen.
    public mutating func beginDismiss() {
        isDismissing = current != nil || phase == .expanded
    }

    /// The screen went out of sight, or came back. What waited is shown from here on.
    public mutating func setPaused(_ paused: Bool) -> Change {
        guard isPaused != paused else { return [] }
        isPaused = paused
        return paused ? [] : presentNext()
    }

    /// Swipe up, a click elsewhere, or the auto collapse timer. What was on screen goes
    /// into the history; the next queued entry follows once the island has closed.
    public mutating func dismiss() -> Change {
        guard current != nil || phase == .expanded else { return [] }
        if isHistoryList { return closeHistoryList() }
        if phase == .expanded {
            // The live list showed every row, so every row has been seen: they go into the
            // history, oldest first so the newest ends up on top, and none of them comes
            // back as a pill when the list has closed.
            for entry in rows { remember(entry) }
            queued = []
        } else if let current {
            remember(current)
        }
        hide()
        return .showing
    }

    /// Every entry that matches, the history included: its row was cleared, or its sender
    /// came to the front, so it has been read.
    public mutating func remove(where matches: (Entry) -> Bool) -> Change {
        history.removeAll(where: matches)
        guard isHistoryList else { return removeLive(remembering: false, where: matches).change }
        let before = queued.count + held.count
        queued.removeAll(where: matches)
        held.removeAll(where: matches)
        var change: Change = queued.count + held.count == before ? [] : [.queue, .showing]
        if let current, matches(current) {
            // An open list loses a row and keeps the rest, whichever row it was.
            if queued.isEmpty { return closeHistoryList() }
            self.current = queued.removeFirst()
            change = [.queue, .showing]
        }
        return change
    }

    /// Live entries whose rows left the store: cleared in Notification Center, or taken
    /// back by the sender. One that was on screen is remembered, and the history keeps what
    /// it has.
    public mutating func removeVanished(recordIDs: Set<Int64>) -> Change {
        removeLive { recordIDs.contains($0.recordID) }.change
    }

    /// Clear all: everything goes, the history and held arrivals too.
    public mutating func clearAll() -> Change {
        queued.removeAll()
        held.removeAll()
        history.removeAll()
        isHistoryList = false
        hide()
        return [.queue, .showing]
    }

    /// The next waiting entry, once the island has closed. A no-op while something is
    /// on screen, while a history list is open, while nobody can see the screen, or when
    /// nothing waits.
    public mutating func presentNext() -> Change {
        guard !isPaused, phase == .hidden, current == nil, !queued.isEmpty else { return [] }
        current = queued.removeFirst()
        phase = .collapsed
        return [.queue, .showing]
    }

    // MARK: - Internals

    /// What a row that joins or leaves the queue asks for. Only an open list draws the queue,
    /// and its window has to fit the rows.
    private var queueChange: Change { phase == .expanded ? [.queue, .showing] : .queue }

    /// Takes live entries away: what waits, what is held, and what is on screen. The rows of
    /// an open history list are not live and stay. `remembering` keeps the one on screen in
    /// the history, for a row that went without being read.
    private mutating func removeLive(
        remembering: Bool = true, where matches: (Entry) -> Bool
    ) -> (change: Change, removedCurrent: Bool) {
        let before = queued.count + held.count
        if !isHistoryList { queued.removeAll(where: matches) }
        held.removeAll(where: matches)
        let change: Change = queued.count + held.count == before ? [] : queueChange
        guard !isHistoryList, let current, matches(current) else { return (change, false) }
        if remembering { remember(current) }
        if phase == .expanded, !queued.isEmpty {
            // An open list loses a row and keeps the rest, whichever row it was.
            self.current = queued.removeFirst()
        } else {
            hide()
        }
        return ([.queue, .showing], true)
    }

    /// Nothing is on screen any more. What arrived while a list faded out is next in line.
    private mutating func hide() {
        current = nil
        phase = .hidden
        isDismissing = false
        queued = QueueTrim.keepNewest(queued + held)
        held = []
    }

    /// The history rows were seen already. Closing their list drops them from the screen
    /// instead of replaying them as pills, keeps them in the history for the next
    /// gesture, and hands the screen to whatever arrived while the list was open.
    private mutating func closeHistoryList() -> Change {
        isHistoryList = false
        queued = []
        hide()
        return [.queue, .showing]
    }

    private mutating func remember(_ entry: Entry) {
        history.removeAll { $0.id == entry.id }
        history.insert(entry, at: 0)
        if history.count > Self.historyLimit {
            history.removeLast(history.count - Self.historyLimit)
        }
    }
}
