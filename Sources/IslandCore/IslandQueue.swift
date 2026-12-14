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
        /// `record.rec_id`, or a negative id for something the app made up itself, such
        /// as the test notification.
        public let id: Int64
        public let notification: IslandNotification
        public let appName: String
        /// The bold first line: the notification's own, or the app's name when it sent
        /// none, cut to the title limit. Worked out once here, not on every redraw.
        public let headline: String
        /// The text under the headline, subtitle and body as one run, cut to the limits.
        public let detail: String

        public init(notification: IslandNotification, appName: String) {
            self.id = notification.id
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

    /// A day of notifications is not a list.
    public static let historyLimit = 20

    public private(set) var phase: Phase = .hidden
    public private(set) var current: Entry?
    /// What waits behind `current`, oldest first. While the history list is open these
    /// are the history rows it draws.
    public private(set) var queued: [Entry] = []
    /// The row opened inside the list, if any. One at a time.
    public private(set) var detailRowID: Int64?
    /// What the island has already shown, newest first, so the menu bar gesture can
    /// open it after the pill has gone.
    public private(set) var history: [Entry] = []
    /// True while the list shows `history` instead of live rows.
    public private(set) var isHistoryList = false
    /// Live arrivals while the history list is open. They wait here, apart from the
    /// history rows in `queued`, and take the screen when the list closes.
    public private(set) var held: [Entry] = []

    public init() {}

    /// The list as drawn: what is showing, then what waits.
    public var rows: [Entry] {
        var all: [Entry] = []
        if let current { all.append(current) }
        all.append(contentsOf: queued)
        return all
    }

    /// Record ids worth checking against the store after a read: everything shown or
    /// waiting to be. Ids the app made up are left out, since no row ever carries them
    /// and the check would report them gone at once.
    public var trackedRecordIDs: [Int64] {
        (rows + held).map(\.id).filter { $0 > 0 }
    }

    /// Notifications nobody has seen yet, for the menu bar badge: the queue behind the
    /// pill, or the live arrivals held behind an open history list. The history rows
    /// the list is drawing were seen already.
    public var pendingCount: Int {
        isHistoryList ? held.count : queued.count
    }

    /// A new notification. One at a time on screen: a burst queues up and each gets the
    /// full display time, which is what a stack of banners does too.
    public mutating func present(_ entry: Entry) -> Change {
        // The same row twice is one notification.
        let known = rows + held + history
        if known.contains(where: { $0.id == entry.id && $0.notification.deliveredAt == entry.notification.deliveredAt }) {
            return []
        }
        // The same id with another delivery time is an older row whose id the store has
        // reused, which it only does once that row is gone. The old entry goes, so no
        // list ever holds one id twice and nothing stale lingers under a live id.
        let removal = removeEntries(where: { $0.id == entry.id }, remember: false)
        if isHistoryList {
            held = QueueTrim.keepNewest(held + [entry])
            return removal.change.union(.queue)
        }
        if current != nil || removal.removedCurrent {
            // A stale row that was on screen closes first, through the same path as any
            // other close, and the new one waits its turn behind it.
            queued = QueueTrim.keepNewest(queued + [entry])
            // An open list draws the queue, so a row that joins it changes what the island
            // shows, and the window has to grow to hold it.
            return removal.change.union(phase == .expanded ? [.queue, .showing] : .queue)
        }
        current = entry
        detailRowID = nil
        phase = .collapsed
        return removal.change.union(.showing)
    }

    /// From the pill to the list.
    public mutating func expand() -> Change {
        guard current != nil else { return [] }
        phase = .expanded
        return .showing
    }

    /// The menu bar gesture. Opens the list whether the pill is on screen, waiting in the
    /// queue, or already gone: with nothing live, the history opens instead, oldest
    /// first, the way the queue was read. With nothing at all the empty list opens,
    /// which answers the gesture better than a menu that ignores it.
    public mutating func showList() -> Change {
        if phase == .expanded { return [] }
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
            detailRowID = nil
            change.insert(.queue)
        }
        phase = .expanded
        change.insert(.showing)
        return change
    }

    /// Back from the list to the pill, with the item still showing. A history list has
    /// no pill to go back to, so it closes.
    public mutating func collapse() -> Change {
        guard current != nil, phase == .expanded else { return [] }
        if isHistoryList { return closeHistoryList() }
        phase = .collapsed
        detailRowID = nil
        return .showing
    }

    /// A swipe down on an opened list. The row under the pointer opens or closes; a
    /// gesture outside the rows closes whatever was open.
    public mutating func toggleDetail(for id: Int64?) -> Change {
        guard phase == .expanded else { return [] }
        if let id, rows.contains(where: { $0.id == id }) {
            detailRowID = detailRowID == id ? nil : id
        } else {
            detailRowID = nil
        }
        return .showing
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
        current = nil
        detailRowID = nil
        phase = .hidden
        return .showing
    }

    /// Every entry that matches, wherever it waits: its sender came to the front, or
    /// its row left the store. An entry that was on screen is remembered in the history.
    public mutating func remove(where matches: (Entry) -> Bool) -> Change {
        removeEntries(where: matches, remember: true).change
    }

    /// Clear all: everything goes, the history and held arrivals too.
    public mutating func clearAll() -> Change {
        queued.removeAll()
        held.removeAll()
        history.removeAll()
        isHistoryList = false
        current = nil
        detailRowID = nil
        phase = .hidden
        return [.queue, .showing]
    }

    /// The next waiting entry, once the island has closed. A no-op while something is
    /// on screen, while a history list is open, or when nothing waits.
    public mutating func presentNext() -> Change {
        guard !isHistoryList, current == nil, !queued.isEmpty else { return [] }
        current = queued.removeFirst()
        detailRowID = nil
        phase = .collapsed
        return [.queue, .showing]
    }

    // MARK: - Internals

    private mutating func removeEntries(
        where matches: (Entry) -> Bool,
        remember rememberCurrent: Bool
    ) -> (change: Change, removedCurrent: Bool) {
        let queuedBefore = queued.count
        let heldBefore = held.count
        queued.removeAll(where: matches)
        held.removeAll(where: matches)
        history.removeAll(where: matches)
        var change: Change = queued.count != queuedBefore || held.count != heldBefore ? [.queue, .showing] : []
        var removedCurrent = false
        if let current, matches(current) {
            removedCurrent = true
            if isHistoryList {
                // The history list loses the row it opens on, and closes. Nothing it
                // held comes back as a pill; the live arrivals it held do.
                change.formUnion(closeHistoryList())
            } else {
                if rememberCurrent { remember(current) }
                if phase == .expanded, !queued.isEmpty {
                    // An open list loses a row and keeps the rest, whichever row it was.
                    self.current = queued.removeFirst()
                } else {
                    self.current = nil
                    phase = .hidden
                }
                change.formUnion([.queue, .showing])
            }
        }
        if let open = detailRowID, !rows.contains(where: { $0.id == open }) {
            detailRowID = nil
        }
        return (change, removedCurrent)
    }

    /// The history rows were seen already. Closing their list drops them from the screen
    /// instead of replaying them as pills, keeps them in the history for the next
    /// gesture, and hands the screen to whatever arrived while the list was open.
    private mutating func closeHistoryList() -> Change {
        isHistoryList = false
        queued = held
        held = []
        current = nil
        detailRowID = nil
        phase = .hidden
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
