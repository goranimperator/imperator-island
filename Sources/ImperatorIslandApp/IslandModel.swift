import AppKit
import Foundation
import IslandCore
import Observation
import SwiftUI

/// The island's state as the views and the controller read it. The rules for what shows
/// next live in `IslandQueue`, where they are tested; this class mirrors its answers into
/// observed properties and turns each change into the redraw it asks for.
@Observable
@MainActor
final class IslandModel {
    typealias Phase = IslandQueue.Phase
    typealias Item = IslandQueue.Entry

    /// What the Clear all button shows. The work itself lives outside the model, since
    /// it is done in Notification Center; the model only carries the state the button draws.
    enum ClearState: Equatable {
        case idle
        case clearing
        case failed(String)
    }

    private(set) var phase: Phase = .hidden
    var clearState: ClearState = .idle
    /// Set by the controller when the list opens: the height of as many rows as the Max
    /// pills setting says, kept inside the screen it opens on.
    var listMaxHeight: CGFloat = 400
    /// Why the app cannot read notifications, nil while it can. An empty list then says
    /// this instead of claiming that there is nothing.
    var storeProblem: String?
    private(set) var item: Item?
    private(set) var queued: [Item] = []
    /// Starts at the banner width, so the first layout is the right width before the first
    /// presentation sets the real one.
    var contentWidth: CGFloat = IslandLayout.bannerWidth

    var onChange: (() -> Void)?
    /// The height the island actually drew. The controller asserts that the window
    /// holds it on every frame, which is what catches a morph that clips.
    var onContentHeight: ((CGFloat) -> Void)?
    /// Queue only changed. Kept apart from `onChange` because the island must not
    /// re-measure or restart its countdown for something it is not showing yet.
    var onQueueChange: (() -> Void)?
    var onOpen: ((Item) -> Void)?
    /// The empty list without access to the store: a click goes where that is fixed.
    var onRequestSettings: (() -> Void)?
    /// The list's Clear all button. It asks the app to clear, at once and without a question.
    var onRequestClearAll: (() -> Void)?

    /// The rules. Not observed itself: the views read the mirrored properties above, so
    /// a change to the queue behind the pill does not redraw the pill.
    @ObservationIgnored private var queue = IslandQueue()
    /// Only one click may be waiting to open an app.
    @ObservationIgnored private var pendingOpen: Task<Void, Never>?
    @ObservationIgnored private var clickState = PillClickState()
    /// Each row's swipe, made when the row is first asked about it and dropped when the list
    /// closes. Held outside observation: a view reads its own state, not this table.
    @ObservationIgnored private var swipeStates: [Item.ID: RowSwipeState] = [:]
    /// Where all the rows stand, from the top left of the hosting view, kept by the list. A
    /// swipe on the trackpad has no view to land on, so it finds its row here.
    @ObservationIgnored var rowsFrame = CGRect.null

    func present(_ notification: IslandNotification, appName: String) {
        apply(queue.present(Item(notification: notification, appName: appName)))
    }

    func expand() {
        apply(queue.expand())
    }

    /// The menu bar's scroll. Opens the list whether the
    /// pill is on screen, still waiting in the queue, or already gone; with nothing at
    /// all it opens the empty list, which says so.
    func showList() {
        apply(queue.showList())
    }

    /// The queue as the list draws it: what is showing, then what waits. Built from the
    /// observed mirrors, so a view that reads it redraws when either changes.
    var rows: [Item] {
        var all: [Item] = []
        if let item { all.append(item) }
        all.append(contentsOf: queued)
        return all
    }

    /// The window height of the open list: the list, the gap under the menu bar and the air
    /// under the last element. The one place the view and the controller read it from.
    var listWindowHeight: CGFloat {
        listLayout.height + IslandMetrics.topMargin + IslandLayout.listBottomPadding
    }

    /// The height of the list and whether it scrolls: the rows with their gaps, the gap
    /// above Clear all and the button's band, up to the cap.
    var listLayout: (height: CGFloat, scrolls: Bool) {
        // The count alone: `rows` would build an array just to be counted.
        let count = queued.count + (item == nil ? 0 : 1)
        guard count > 0 else {
            // One row, and the button again when a clear failed: it is the way to try again.
            let height = clearFailure == nil ? IslandLayout.queueRowHeight : IslandLayout.maxListHeight(visibleRows: 1)
            return (min(listMaxHeight, height), false)
        }
        let content = IslandLayout.maxListHeight(visibleRows: count)
        return (min(listMaxHeight, content), content > listMaxHeight)
    }

    /// Where Clear all's band starts, from the top of the list. Every row has faded to
    /// nothing by there.
    var clearAllTop: CGFloat { listLayout.height + IslandMetrics.topMargin - IslandLayout.clearAllBand }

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

    /// A click on a row in the list, or VoiceOver's press. An open row closes. Else the path is
    /// the pill's: open the sender and let go of its entries. The activation listener would do
    /// the same a moment later, and doing it here keeps the row from lingering if the app takes
    /// its time coming forward.
    func pressRow(_ row: Item) {
        let state = swipeState(for: row.id)
        if state.isOpen || state.reveal > 1 {
            state.close()
        } else {
            onOpen?(row)
        }
    }

    /// The fade out has started, and `dismiss` follows when it is done.
    func beginDismiss() {
        queue.beginDismiss()
    }

    var isDismissing: Bool { queue.isDismissing }

    /// Nobody can see the screen: arrivals wait until somebody can.
    func setPaused(_ paused: Bool) {
        apply(queue.setPaused(paused))
    }

    /// Swipe up, a click elsewhere, or the auto collapse timer.
    func dismiss() {
        guard item != nil || phase == .expanded else { return }
        // A failed clear has been read once its list closes. It must not stay on the button.
        if phase == .expanded, clearFailure != nil { clearState = .idle }
        cancelPendingOpen()
        apply(queue.dismiss())
    }

    /// What went wrong with the last clear, until the list that says so has closed.
    var clearFailure: String? {
        if case .failed(let reason) = clearState { return reason }
        return nil
    }

    /// A click on the pill: opens the app that sent it.
    func open() {
        guard let item else { return }
        onOpen?(item)
    }

    /// Record ids the island is showing or holding. The reader checks these against
    /// the store after every read; made up ids are never among them.
    var activeRecordIDs: [Int64] {
        queue.trackedRecordIDs
    }

    /// What the menu bar badge counts: notifications waiting that nobody has seen.
    var pendingCount: Int {
        queue.pendingCount
    }

    /// Every entry from an app that just came to the front. This is the rule the whole
    /// app is built on: the island shows what you have not seen, and opening the sender
    /// means you have seen it.
    @discardableResult
    func removeAll(bundleIdentifier: String) -> Bool {
        let change = queue.remove {
            BundleMatch.matches(activated: bundleIdentifier, bundleIdentifier: $0.notification.bundleIdentifier)
        }
        apply(change)
        return !change.isEmpty
    }

    /// Entries whose row is gone from the store, which is what clearing the banner in
    /// Notification Center does.
    @discardableResult
    func removeQueued(recordIDs: Set<Int64>) -> Bool {
        guard !recordIDs.isEmpty else { return false }
        let change = queue.removeVanished(recordIDs: recordIDs)
        apply(change)
        return !change.isEmpty
    }

    /// The list's Clear all button. The model does not clear by itself: it hands the request
    /// to the app, which does the work.
    func requestClearAll() {
        onRequestClearAll?()
    }

    /// Clear all: the queue goes at once and the notification centre follows. False while a
    /// clear is already running.
    @discardableResult
    func clearAll() -> Bool {
        guard clearState != .clearing else { return false }
        clearState = .clearing
        cancelPendingOpen()
        apply(queue.clearAll())
        return true
    }

    func finishClear(_ state: ClearState) {
        clearState = state
        // An open list makes room for its Try again button, and takes the keyboard back from
        // Notification Center.
        if phase == .expanded { onChange?() }
    }

    /// Pops the next waiting item once the island has closed. No-op when something
    /// newer already took the screen, a history list is open, or the queue ran dry.
    func presentNext() {
        apply(queue.presentNext())
    }

    /// Mirrors the queue into the observed properties, writing only what changed so a
    /// view that reads one of them is not redrawn for another, then asks for the redraws
    /// the change named: the queue first, then the island.
    private func apply(_ change: IslandQueue.Change) {
        if phase != queue.phase {
            phase = queue.phase
            if phase != .expanded { swipeStates.removeAll() }
        }
        if item != queue.current { item = queue.current }
        if queued != queue.queued { queued = queue.queued }
        if change.contains(.queue) { onQueueChange?() }
        if change.contains(.showing) { onChange?() }
    }

    // MARK: - Row swipes

    func swipeState(for id: Item.ID) -> RowSwipeState {
        if let state = swipeStates[id] { return state }
        let state = RowSwipeState()
        swipeStates[id] = state
        return state
    }

    /// The row under a point, or nil. Worked out from where the rows start, so a scroll reports
    /// one place and not twenty. Under Clear all the rows have faded out: none to find.
    func rowID(at point: CGPoint) -> Item.ID? {
        guard rowsFrame.contains(point), point.y < clearAllTop else { return nil }
        let rows = rows
        return IslandLayout.rowIndex(at: point.y - rowsFrame.minY, count: rows.count).map { rows[$0].id }
    }

    /// One row is open at a time, as on the lock screen.
    private func closeSwipes(except id: Item.ID) {
        for (key, state) in swipeStates where key != id && (state.isOpen || state.reveal > 0) {
            state.close()
        }
    }

    func swipeBegan(_ id: Item.ID) {
        closeSwipes(except: id)
        swipeState(for: id).begin()
    }

    func swipeMoved(_ id: Item.ID, by dx: CGFloat, at time: TimeInterval) {
        swipeState(for: id).drag(by: dx, at: time, rowWidth: IslandLayout.bannerWidth)
    }

    /// The fingers lifted.
    func swipeEnded(_ id: Item.ID) {
        if swipeState(for: id).end(rowWidth: IslandLayout.bannerWidth) == .clear { clearSoon(id) }
    }

    /// The Clear pill, or VoiceOver's Clear: the row leaves the way a full swipe sends it.
    func swipeAway(_ id: Item.ID) {
        closeSwipes(except: id)
        swipeState(for: id).clear(rowWidth: IslandLayout.bannerWidth)
        clearSoon(id)
    }

    /// The Clear pill takes the whole row first, and the row goes a moment later.
    private func clearSoon(_ id: Item.ID) {
        guard let row = rows.first(where: { $0.id == id }) else { return }
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(190))
            self?.clearRow(row)
        }
    }

    /// Drops one row from the list and from the history. The notification stays in
    /// Notification Center: Clear all is the button that clears that.
    func clearRow(_ row: Item) {
        swipeStates[row.id] = nil
        apply(queue.remove { $0.id == row.id })
    }
}
