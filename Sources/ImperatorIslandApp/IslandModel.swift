import AppKit
import Foundation
import IslandCore
import Observation
import SwiftUI

@Observable
@MainActor
final class IslandModel {
    enum Phase {
        case hidden
        case collapsed
        case expanded
    }

    struct Item: Identifiable, Equatable {
        let id: Int64
        var notification: IslandNotification
        var appName: String

        static func == (lhs: Item, rhs: Item) -> Bool {
            lhs.id == rhs.id
        }
    }

    /// What the Clear all button shows. The work itself lives outside the model, since
    /// it stops a system daemon; the model only carries the state the button draws.
    enum ClearState: Equatable {
        case idle
        case clearing
        case failed(String)
    }

    var phase: Phase = .hidden
    var clearState: ClearState = .idle
    /// Set by the controller from the screen the island is on, so the list never
    /// grows past half of it.
    var listMaxHeight: CGFloat = 400
    /// Set by the controller's pointer tracking. Hover belongs to the form, never to the
    /// empty rectangle around it.
    var isPointerInside = false
    /// 0 while hidden, 1 while shown. The panel is already at its final size when
    /// this animates, so the presentation is a compositor scale instead of a
    /// window resize per frame.
    var presentScale: CGFloat = 0
    var item: Item?
    var queued: [Item] = []
    /// The row opened inside the list, if any. One at a time: a second swipe on
    /// another row opens that one and closes the first.
    var detailRowID: Int64?
    /// Starts at the panel's own starting width, so the first, offscreen layout is not
    /// a 300 pt wide tree inside a 208 pt window, drawn clipped until the first
    /// presentation sets the real width.
    var contentWidth: CGFloat = IslandMetrics.collapsedWidth

    var onChange: (() -> Void)?
    /// The height the island actually drew. The controller asserts that the window
    /// holds it on every frame, which is what catches a morph that clips.
    var onContentHeight: ((CGFloat) -> Void)?
    /// Queue only changed. Kept apart from `onChange` because the island must not
    /// re-measure or restart its countdown for something it is not showing yet.
    var onQueueChange: (() -> Void)?
    var onOpen: ((Item) -> Void)?
    var onClearAll: (() -> Void)?
    /// What the island has already shown, newest first, so the menu bar gesture can
    /// open it after the pill has gone. Bounded: a day of notifications is not a list.
    private var history: [Item] = []
    private static let historyLimit = 20
    /// True while the list shows that history instead of live rows. Closing it must not
    /// replay old entries as pills.
    private var isHistoryList = false
    /// Only one click may be waiting to open an app.
    private var pendingOpen: Task<Void, Never>?
    private var clickState = PillClickState()

    func present(_ notification: IslandNotification, appName: String) {
        let newItem = Item(id: notification.id, notification: notification, appName: appName)
        if item != nil {
            // One at a time. A burst of notifications queues up and each gets the
            // full display time, which is what a stack of banners does too.
            queued = QueueTrim.keepNewest(queued + [newItem])
            onQueueChange?()
            return
        }
        item = newItem
        phase = .collapsed
        onChange?()
    }

    func expand() {
        guard item != nil else { return }
        phase = .expanded
        onChange?()
    }

    /// The menu bar's double click and swipe down. Opens the list whether the pill is on
    /// screen, still waiting in the queue, or already gone: what the island has shown
    /// is kept, newest first, so the gesture always has something to open. False only
    /// when nothing has ever arrived, which leaves the menu to the caller.
    @discardableResult
    func showList() -> Bool {
        if phase == .expanded { return true }
        if item == nil, queued.isEmpty, !history.isEmpty {
            // The list walks the history oldest first, the way the queue was read. The
            // history itself stays: closing the list puts it back where it was, so the
            // next double click has something to open.
            queued = history.reversed()
            isHistoryList = true
        }
        guard item != nil || !queued.isEmpty else {
            // Nothing to list, and the list still opens. An empty island that says so
            // is a better answer to the gesture than a menu that ignores it.
            phase = .expanded
            onChange?()
            return true
        }
        if item == nil {
            item = queued.removeFirst()
            detailRowID = nil
            onQueueChange?()
        }
        phase = .expanded
        onChange?()
        return true
    }

    /// Back from the list to the pill, with the item still showing. The counterpart to
    /// `expand`, and the shrinking half of the morph.
    func collapse() {
        guard item != nil, phase == .expanded else { return }
        if isHistoryList {
            historyListClosed()
            return
        }
        phase = .collapsed
        detailRowID = nil
        onChange?()
    }

    /// The queue as the list draws it: what is showing, then what waits.
    var rows: [Item] {
        var all: [Item] = []
        if let item { all.append(item) }
        all.append(contentsOf: queued)
        return all
    }

    /// Height of every row as drawn. An opened row is measured from its own text, the
    /// rest are the fixed row height.
    var rowHeights: [CGFloat] {
        let textWidth = max(0, contentWidth - 68)
        return rows.map { row in
            guard row.id == detailRowID else { return IslandLayout.queueRowHeight }
            return IslandLayout.detailRowHeight(
                title: row.notification.title.isEmpty ? row.appName : row.notification.title,
                body: row.notification.body,
                width: textWidth
            )
        }
    }

    var listHeight: CGFloat {
        // One read of `rowHeights`: it builds the row array and measures the open row,
        // and this property is read from layout.
        let heights = rowHeights
        guard !heights.isEmpty else {
            return min(listMaxHeight, IslandLayout.emptyListHeight + IslandLayout.listBandHeight)
        }
        let total = heights.reduce(0, +)
        let gaps = CGFloat(max(0, heights.count - 1)) * IslandLayout.rowSpacing
        // Rows plus the fade and button band. Sizing the list to the rows alone put the
        // first row inside the bottom fade, where it read as a ghost.
        return min(listMaxHeight, total + gaps + IslandLayout.listBandHeight)
    }

    /// A swipe down on an opened list. The row under the pointer opens or closes; a
    /// gesture outside the rows closes whatever was open.
    func toggleDetail(for id: Int64?) {
        guard phase == .expanded else { return }
        if let id, rows.contains(where: { $0.id == id }) {
            detailRowID = detailRowID == id ? nil : id
        } else {
            detailRowID = nil
        }
        onChange?()
    }

    /// A click on the pill. The rule lives in `PillClickState`; the model only owns the
    /// timer it asks for.
    func handleClick(clickCount: Int) {
        guard item != nil else { return }
        switch clickState.click(count: clickCount, doubleClickInterval: NSEvent.doubleClickInterval) {
        case .waitForSecondClick(let seconds):
            pendingOpen?.cancel()
            pendingOpen = Task { [weak self] in
                try? await Task.sleep(for: .seconds(seconds))
                guard let self, !Task.isCancelled else { return }
                self.pendingOpen = nil
                guard self.clickState.waitElapsed() == .openApp else { return }
                self.open()
            }
        case .showList:
            pendingOpen?.cancel()
            pendingOpen = nil
            expand()
        case .openApp, .ignore:
            break
        }
    }

    /// The island closed or was dismissed while a click was waiting, so the wait must
    /// not open an app afterwards.
    private func cancelPendingOpen() {
        pendingOpen?.cancel()
        pendingOpen = nil
        clickState.cancelWait()
    }

    /// A row in the list. The path is the pill's: open the sender and let go of its
    /// entries. The activation listener would do the same a moment later, and doing it
    /// here keeps the row from lingering if the app takes its time coming forward.
    func openRow(_ row: Item) {
        onOpen?(row)
    }

    /// Swipe up, a click elsewhere, or the auto collapse timer.
    func dismiss() {
        guard item != nil || phase == .expanded else { return }
        cancelPendingOpen()
        if isHistoryList {
            historyListClosed()
            return
        }
        if let item { remember(item) }
        item = nil
        detailRowID = nil
        phase = .hidden
        onChange?()
    }

    /// The old entries were already seen. Closing their list drops them instead of
    /// letting them come back one pill at a time.
    private func historyListClosed() {
        isHistoryList = false
        queued.removeAll()
        item = nil
        detailRowID = nil
        phase = .hidden
        onQueueChange?()
        onChange?()
    }

    private func remember(_ item: Item) {
        history.removeAll { $0.id == item.id }
        history.insert(item, at: 0)
        if history.count > Self.historyLimit {
            history.removeLast(history.count - Self.historyLimit)
        }
    }

    /// A click on the pill, or the Open app button in the preview.
    func open() {
        guard let item else { return }
        onOpen?(item)
    }

    /// Record ids the island is showing or holding. The reader checks these against
    /// the store after every read.
    var activeRecordIDs: [Int64] {
        var ids = queued.map(\.id)
        if let item { ids.append(item.id) }
        return ids
    }

    /// Every entry from an app that just came to the front. This is the rule the whole
    /// app is built on: the island shows what you have not seen, and opening the sender
    /// means you have seen it.
    @discardableResult
    func removeAll(bundleIdentifier: String) -> Bool {
        let before = queued.count
        queued.removeAll {
            BundleMatch.matches(activated: bundleIdentifier, bundleIdentifier: $0.notification.bundleIdentifier)
        }
        history.removeAll {
            BundleMatch.matches(activated: bundleIdentifier, bundleIdentifier: $0.notification.bundleIdentifier)
        }
        var removedCurrent = false
        if let item,
           BundleMatch.matches(activated: bundleIdentifier, bundleIdentifier: item.notification.bundleIdentifier) {
            if !isHistoryList { remember(item) }
            self.item = nil
            phase = .hidden
            removedCurrent = true
        }
        guard queued.count != before || removedCurrent else { return false }
        onQueueChange?()
        onChange?()
        return true
    }

    /// Entries whose row is gone from the store, which is what clearing the banner in
    /// Notification Center does.
    @discardableResult
    func removeQueued(recordIDs: Set<Int64>) -> Bool {
        guard !recordIDs.isEmpty else { return false }
        let before = queued.count
        queued = QueueTrim.removing(recordIDs: recordIDs, from: queued, id: \.id)
        history.removeAll { recordIDs.contains($0.id) }
        var removedCurrent = false
        if let item, recordIDs.contains(item.id) {
            // The row left the store, which is what a sender withdrawing it does. It
            // was on screen, so it belongs in the history the menu bar gesture opens.
            if !isHistoryList { remember(item) }
            self.item = nil
            phase = .hidden
            removedCurrent = true
        }
        guard queued.count != before || removedCurrent else { return false }
        onQueueChange?()
        onChange?()
        return true
    }

    /// Clear all: the queue goes at once and the notification centre follows. One entry
    /// point, taken by both the button in the list and the one in the menu, so neither
    /// can ever clear half of it.
    func requestClearAll() {
        guard clearState != .clearing else { return }
        clearState = .clearing
        cancelPendingOpen()
        queued.removeAll()
        history.removeAll()
        isHistoryList = false
        item = nil
        detailRowID = nil
        phase = .hidden
        onQueueChange?()
        onChange?()
        onClearAll?()
    }

    func finishClear(_ state: ClearState) {
        clearState = state
    }

    /// Pops the next waiting item once the island has closed. No-op when something
    /// newer already took the screen or the queue ran dry.
    func presentNext() {
        guard item == nil, !queued.isEmpty else { return }
        item = queued.removeFirst()
        detailRowID = nil
        phase = .collapsed
        onQueueChange?()
        onChange?()
    }
}
