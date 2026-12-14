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
    /// it stops a system daemon; the model only carries the state the button draws.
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
    /// Set by the controller's pointer tracking, which is the only reader. Hover belongs to
    /// the form, never to the empty rectangle around it. Not observed: no view reads it.
    @ObservationIgnored var isPointerInside = false
    /// Where each list row is drawn, in the list's own coordinates, kept by the rows as they
    /// move. The controller finds the row under the pointer from these, so a scrolled list
    /// names the right row. Not observed: it changes on every scroll frame.
    @ObservationIgnored var rowFrames: [Int64: CGRect] = [:]
    private(set) var item: Item?
    private(set) var queued: [Item] = []
    /// The row opened inside the list, if any. One at a time: a second swipe on
    /// another row opens that one and closes the first.
    private(set) var detailRowID: Int64?
    /// Starts at the banner width, so the first layout is the right width before the first
    /// presentation sets the real one.
    var contentWidth: CGFloat = IslandMetrics.collapsedWidth

    var onChange: (() -> Void)?
    /// The height the island actually drew. The controller asserts that the window
    /// holds it on every frame, which is what catches a morph that clips.
    var onContentHeight: ((CGFloat) -> Void)?
    /// Queue only changed. Kept apart from `onChange` because the island must not
    /// re-measure or restart its countdown for something it is not showing yet.
    var onQueueChange: (() -> Void)?
    var onOpen: ((Item) -> Void)?
    /// The list's Clear all button. It asks the app to clear, at once and without a question.
    var onRequestClearAll: (() -> Void)?

    /// The rules. Not observed itself: the views read the mirrored properties above, so
    /// a change to the queue behind the pill does not redraw the pill.
    @ObservationIgnored private var queue = IslandQueue()
    /// Only one click may be waiting to open an app.
    @ObservationIgnored private var pendingOpen: Task<Void, Never>?
    @ObservationIgnored private var clickState = PillClickState()

    func present(_ notification: IslandNotification, appName: String) {
        apply(queue.present(Item(notification: notification, appName: appName)))
    }

    func expand() {
        apply(queue.expand())
    }

    /// The menu bar's double click, scroll and swipe down. Opens the list whether the
    /// pill is on screen, still waiting in the queue, or already gone; with nothing at
    /// all it opens the empty list, which says so.
    func showList() {
        apply(queue.showList())
    }

    /// Back from the list to the pill, with the item still showing. The counterpart to
    /// `expand`, and the shrinking half of the morph.
    func collapse() {
        apply(queue.collapse())
    }

    /// The queue as the list draws it: what is showing, then what waits. Built from the
    /// observed mirrors, so a view that reads it redraws when either changes.
    var rows: [Item] {
        var all: [Item] = []
        if let item { all.append(item) }
        all.append(contentsOf: queued)
        return all
    }

    /// Height of every row as drawn. An opened row is measured from its own text, the
    /// rest are the fixed row height.
    var rowHeights: [CGFloat] {
        let textWidth = max(0, contentWidth - IslandLayout.rowTextInset)
        return rows.map { row in
            guard row.id == detailRowID else { return IslandLayout.queueRowHeight }
            return IslandLayout.detailRowHeight(text: row.notification.lines.openText, width: textWidth)
        }
    }

    /// The window height of the open list: the list, the gap under the menu bar and the air
    /// under the last element. The one place the view and the controller read it from.
    var listWindowHeight: CGFloat {
        listLayout.height + IslandMetrics.topMargin + IslandLayout.listBottomPadding
    }

    /// The row under a point, `y` points down from the top of the list window, or nil in
    /// the gaps, above the first row and under the last. A row that has faded out under
    /// Clear all is not under the pointer.
    func rowID(atListY y: CGFloat) -> Int64? {
        let buttonTop = listLayout.height + IslandMetrics.topMargin - IslandLayout.clearAllBand
        guard y < buttonTop else { return nil }
        return rows.first { row in
            guard let frame = rowFrames[row.id] else { return false }
            return y >= frame.minY && y < frame.maxY
        }?.id
    }

    /// The rows with their gaps, the gap above Clear all and the button's band: what the
    /// list needs to show everything without scrolling.
    private static func contentHeight(of heights: [CGFloat]) -> CGFloat {
        let gaps = CGFloat(max(0, heights.count - 1)) * IslandLayout.rowSpacing
        return heights.reduce(0, +) + gaps + IslandLayout.clearAllBand + IslandLayout.clearAllGap
    }

    /// True when the rows plus the button are taller than the cap, so the list scrolls and
    /// its rows fade out before the Clear all band.
    var listScrolls: Bool { listLayout.scrolls }

    /// Row heights, list height and whether it scrolls, from one measurement of the rows,
    /// for a view that needs all three in the same layout pass.
    var listLayout: (heights: [CGFloat], height: CGFloat, scrolls: Bool) {
        let heights = rowHeights
        guard !heights.isEmpty else {
            return (heights, min(listMaxHeight, IslandLayout.queueRowHeight), false)
        }
        let content = Self.contentHeight(of: heights)
        return (heights, min(listMaxHeight, content), content > listMaxHeight)
    }

    /// A swipe down on an opened list. The row under the pointer opens or closes; a
    /// gesture outside the rows closes whatever was open.
    func toggleDetail(for id: Int64?) {
        apply(queue.toggleDetail(for: id))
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
        apply(queue.dismiss())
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
        let change = queue.remove { recordIDs.contains($0.id) }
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
        if phase != queue.phase { phase = queue.phase }
        if item != queue.current { item = queue.current }
        if queued != queue.queued { queued = queue.queued }
        if detailRowID != queue.detailRowID { detailRowID = queue.detailRowID }
        if change.contains(.queue) { onQueueChange?() }
        if change.contains(.showing) { onChange?() }
    }
}
