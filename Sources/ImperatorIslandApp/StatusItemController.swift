import AppKit
import IslandCore
import Observation
import SwiftUI
import os

@MainActor
final class StatusItemController {
    private let app: AppDelegate
    private let statusItem: NSStatusItem
    private let panel: MenuBarPanel
    private let hosting: NSHostingView<MenuPanelView>
    private var globalMonitor: Any?
    private var localMonitor: Any?
    /// Menu bar wide swipe: a mouse down anywhere in the bar, followed by a downward
    /// drag of its own. Global monitors see clicks on other apps' menu bar items, which
    /// is the whole bar except our own icon.
    private var menuBarMonitor: Any?
    /// Menu bar wide scroll: a trackpad swipe or a few wheel notches over the bar opens
    /// the list. A drag needs a press and a release that never arrive; a scroll is one
    /// kind of event, so there is nothing to lose on the way.
    private var menuBarScrollMonitor: Any?
    private var menuBarScrollLocalMonitor: Any?
    private var scrollTravel: CGFloat = 0
    private var lastScrollAt = Date.distantPast
    private var scrollConsumed = false
    private var menuBarDragMonitors: [Any] = []
    private var menuBarDragStart: NSPoint?
    private var menuBarDragging = false
    private var needsLayout = true
    /// Gesture trouble is invisible otherwise: whether the overlay saw the mouse at all
    /// is the first question, and the answer is in the log.
    private let logger = Logger(subsystem: "com.goran.ImperatorIsland", category: "status")

    init(app: AppDelegate) {
        self.app = app
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.panel = MenuBarPanel(
            contentRect: NSRect(x: 0, y: 0, width: MenuPanelMetrics.width, height: 200),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        self.hosting = NSHostingView(rootView: MenuPanelView(app: app))
        configureStatusItem()
        configurePanel()
        observeContent()
    }

    private func configureStatusItem() {
        guard let button = statusItem.button else { return }
        button.image = MenuBarIcon.make(size: 18)
        button.imagePosition = .imageOnly
        button.toolTip = "Imperator Island. Double click for notifications."
        // The button's own action cannot tell a double click from two single ones: on
        // macOS 27 both clicks arrive with `clickCount` 1. A transparent view over the
        // button reads the mouse downs itself and compares their timestamps instead.
        let overlay = StatusItemClickOverlay(frame: button.bounds)
        overlay.autoresizingMask = [.width, .height]
        overlay.onTogglePanel = { [weak self] in self?.toggle() }
        overlay.onClosePanel = { [weak self] in self?.close() }
        overlay.onDoubleClick = { [weak self] in
            guard let self else { return }
            // The list first. If the queue is empty there is nothing to show, so the
            // menu comes back instead of leaving an empty click.
            let shown = self.app.showNotificationList()
            self.logger.info("status double click, list shown \(shown, privacy: .public)")
            if !shown { self.open() }
        }
        // A swipe down from the icon is the second way to the list, the one a hand
        // already knows from the pill.
        overlay.onSwipeDown = { [weak self] in
            guard let self else { return }
            let shown = self.app.showNotificationList()
            self.logger.info("status swipe down, list shown \(shown, privacy: .public)")
        }
        overlay.onSawMouseDown = { [weak self] count in
            self?.logger.info("status mouse down \(count, privacy: .public)")
        }
        overlay.onSawDrag = { [weak self] in
            self?.logger.info("status drag started")
        }
        overlay.onSawMouseEvent = { [weak self] kind in
            self?.logger.info("status event \(kind, privacy: .public)")
        }
        button.addSubview(overlay)
        installMenuBarSwipe()
        installMenuBarScroll()
        logger.info("status item frame \(String(describing: button.bounds), privacy: .public), overlay \(String(describing: overlay.frame), privacy: .public)")
        updateBadge(app.queuedCount)
    }

    /// A red dot in the icon corner only while something waits behind the item on
    /// screen, drawn into the bitmap so it keeps its colour in any menu bar. A single
    /// arrival is what the island itself shows, so the icon stays plain for it.
    private func updateBadge(_ count: Int) {
        guard let button = statusItem.button else { return }
        // The overlay is laid out before the item has a width. Without this, an item
        // that reported zero bounds at configure time would keep a zero sized overlay
        // that never receives a click.
        if let overlay = button.subviews.first {
            overlay.frame = button.bounds
        }
        button.alphaValue = 1
        button.imagePosition = .imageOnly
        button.image = MenuBarIcon.make(size: 18, badge: count > 0)
    }

    private func configurePanel() {
        panel.level = .popUpMenu
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.onEscape = { [weak self] in self?.close() }

        let background = MenuBarPanelBackground(frame: .zero)
        hosting.translatesAutoresizingMaskIntoConstraints = false
        background.addSubview(hosting)
        NSLayoutConstraint.activate([
            hosting.leadingAnchor.constraint(equalTo: background.leadingAnchor),
            hosting.trailingAnchor.constraint(equalTo: background.trailingAnchor),
            hosting.topAnchor.constraint(equalTo: background.topAnchor),
            hosting.bottomAnchor.constraint(equalTo: background.bottomAnchor)
        ])
        panel.contentView = background
    }

    /// Observation delivers the change on the willSet edge, before the value is
    /// readable, so the next read happens in a task on the following turn of the
    /// run loop. Re-arming first keeps the tracking alive for the next change.
    private func observeContent() {
        withObservationTracking {
            _ = app.state
            _ = app.queuedCount
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.observeContent()
                self.layoutChanged()
                self.updateBadge(self.app.queuedCount)
            }
        }
    }

    /// One click opens the menu. Two open the notification list, which is the only way
    /// back to it once the pill has collapsed on its own. The first click of the pair
    /// has already opened the menu, so the second closes it first.
    func toggle() {
        if panel.isVisible {
            close()
        } else {
            open()
        }
    }

    func open() {
        if needsLayout { applyLayout() }
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate()
        installMonitors()
    }

    func close() {
        removeMonitors()
        panel.orderOut(nil)
    }

    private func installMenuBarSwipe() {
        guard menuBarMonitor == nil else { return }
        menuBarMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] _ in
            Task { @MainActor in self?.menuBarPressed() }
        }
    }

    private func menuBarPressed() {
        let point = NSEvent.mouseLocation
        guard isInMenuBar(point) else { return }
        logger.info("menu bar press at \(Int(point.x), privacy: .public),\(Int(point.y), privacy: .public)")
        endMenuBarDrag()
        menuBarDragStart = point
        menuBarDragging = false
        let moved = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDragged]) { [weak self] _ in
            Task { @MainActor in self?.menuBarMoved() }
        }
        let ended = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseUp]) { [weak self] _ in
            Task { @MainActor in self?.menuBarEnded() }
        }
        menuBarDragMonitors = [moved, ended].compactMap { $0 }
    }

    private func menuBarMoved() {
        guard let start = menuBarDragStart, !menuBarDragging else { return }
        let point = NSEvent.mouseLocation
        guard abs(point.x - start.x) > 4 || abs(point.y - start.y) > 4 else { return }
        menuBarDragging = true
        logger.info("menu bar drag started")
    }

    private func menuBarEnded() {
        defer { endMenuBarDrag() }
        // The drag itself is not required to have been seen: the travel between press
        // and release is enough, and some menu bar presses swallow the dragged events.
        guard let start = menuBarDragStart else { return }
        let point = NSEvent.mouseLocation
        let dx = abs(point.x - start.x)
        let dy = start.y - point.y
        logger.info("menu bar drag ended, dx \(Int(dx), privacy: .public) dy \(Int(dy), privacy: .public)")
        guard dy >= 12, dx < dy else { return }
        let shown = app.showNotificationList()
        logger.info("menu bar swipe, list shown \(shown, privacy: .public)")
    }

    private func endMenuBarDrag() {
        for monitor in menuBarDragMonitors { NSEvent.removeMonitor(monitor) }
        menuBarDragMonitors.removeAll()
        menuBarDragStart = nil
        menuBarDragging = false
    }

    /// Scroll down over the bar opens the list. The pointer has to be in the bar band
    /// when the gesture starts, so a scroll inside any app stays with that app.
    ///
    /// Two monitors: a global one sees scrolls that go to other apps, and a local one
    /// sees the scroll over our own icon, which belongs to this app. Both feed the same
    /// accumulator, since only one of them answers each event.
    private func installMenuBarScroll() {
        guard menuBarScrollMonitor == nil else { return }
        menuBarScrollMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.scrollWheel]) { [weak self] event in
            // Read the event here. It is only valid while this handler runs.
            let travel = IslandSwipe.wheelTravel(
                event.scrollingDeltaY,
                inverted: event.isDirectionInvertedFromDevice,
                precise: event.hasPreciseScrollingDeltas
            )
            let momentum = event.momentumPhase != []
            let point = NSEvent.mouseLocation
            Task { @MainActor in
                self?.menuBarScrolled(travel: travel, momentum: momentum, at: point)
            }
        }
        menuBarScrollLocalMonitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel]) { [weak self] event in
            let travel = IslandSwipe.wheelTravel(
                event.scrollingDeltaY,
                inverted: event.isDirectionInvertedFromDevice,
                precise: event.hasPreciseScrollingDeltas
            )
            let momentum = event.momentumPhase != []
            let point = NSEvent.mouseLocation
            Task { @MainActor in
                self?.menuBarScrolled(travel: travel, momentum: momentum, at: point)
            }
            return event
        }
    }

    private func menuBarScrolled(travel: CGFloat, momentum: Bool, at point: NSPoint) {
        // Inertia keeps coming after the fingers lift. The list opens on the fingers,
        // not on the coast that follows them.
        if momentum { return }
        guard isInMenuBar(point) else {
            scrollTravel = 0
            return
        }
        let now = Date.now
        if now.timeIntervalSince(lastScrollAt) > 0.35 {
            scrollTravel = 0
            scrollConsumed = false
        }
        lastScrollAt = now
        guard !scrollConsumed else { return }
        scrollTravel += travel
        // Down the page opens the list and up closes it, with the same threshold in
        // both directions, so one gesture does one thing.
        if scrollTravel <= -IslandSwipe.threshold {
            scrollTravel = 0
            scrollConsumed = true
            // The menu is already up, so there is nothing to open.
            guard !panel.isVisible else { return }
            let shown = app.showNotificationList()
            logger.info("menu bar scroll, list shown \(shown, privacy: .public)")
        } else if scrollTravel >= IslandSwipe.threshold {
            scrollTravel = 0
            scrollConsumed = true
            let closed = app.closeNotificationList()
            logger.info("menu bar scroll up, list closed \(closed, privacy: .public)")
        }
    }

    /// The bar is the strip between the top of the screen and the top of the usable area.
    /// Zero when the bar is hidden, and then there is nothing to swipe in.
    private func isInMenuBar(_ point: NSPoint) -> Bool {
        for screen in NSScreen.screens {
            let band = screen.frame.maxY - screen.visibleFrame.maxY
            guard band > 0 else { continue }
            if point.x >= screen.frame.minX, point.x <= screen.frame.maxX,
               point.y >= screen.frame.maxY - band, point.y <= screen.frame.maxY {
                return true
            }
        }
        return false
    }

    /// Every state change lands here. Laying a hidden panel out on each of them is
    /// wasted work: the flag is enough until the panel is actually shown.
    func layoutChanged() {
        needsLayout = true
        guard panel.isVisible else { return }
        applyLayout()
    }

    private func applyLayout() {
        needsLayout = false
        hosting.layoutSubtreeIfNeeded()
        let fitted = hosting.fittingSize
        let height = max(1, ceil(fitted.height))
        panel.setContentSize(NSSize(width: MenuPanelMetrics.width, height: height))
        position()
    }

    private func position() {
        guard let button = statusItem.button,
              let buttonWindow = button.window
        else { return }
        let buttonFrame = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        let screen = buttonWindow.screen ?? NSScreen.main
        let visible = screen?.visibleFrame ?? .zero

        var x = buttonFrame.midX - MenuPanelMetrics.width / 2
        x = min(max(x, visible.minX + MenuPanelMetrics.screenEdgeInset), visible.maxX - MenuPanelMetrics.width - MenuPanelMetrics.screenEdgeInset)
        let y = visible.maxY - panel.frame.height - MenuPanelMetrics.gapBelowMenuBar
        panel.setFrameOrigin(NSPoint(x: x, y: y))
    }

    private func installMonitors() {
        removeMonitors()
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in self?.closeIfPointerOutside() }
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            Task { @MainActor in self?.closeIfPointerOutside() }
            return event
        }
    }

    private func removeMonitors() {
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        globalMonitor = nil
        localMonitor = nil
    }

    /// Decide by pointer location, never by which window the event landed in. The
    /// first click into an inactive accessory app arrives as a global event before
    /// the control sees it, and closing on that would dismiss the panel under the
    /// click. A click on the status item is left to the button action, which is the
    /// toggle.
    private func closeIfPointerOutside() {
        let pointer = NSEvent.mouseLocation
        if panel.frame.contains(pointer) { return }
        if let button = statusItem.button,
           let window = button.window,
           window.convertToScreen(button.convert(button.bounds, to: nil)).contains(pointer) {
            return
        }
        close()
    }
}

/// Single click, double click and swipe down on the status item, read by hand.
///
/// `statusItem.menu` would hand the click to AppKit and swallow the second one of a
/// double click, and the button's own action reports `clickCount` 1 for both clicks of
/// a double click on macOS 27. So this view covers the button and compares the
/// timestamps of two mouse downs against the app's own half second.
private final class StatusItemClickOverlay: NSView {
    var onTogglePanel: (() -> Void)?
    var onClosePanel: (() -> Void)?
    var onDoubleClick: (() -> Void)?
    var onSwipeDown: (() -> Void)?
    var onSawMouseDown: ((TimeInterval) -> Void)?
    var onSawDrag: (() -> Void)?
    var onSawMouseEvent: ((String) -> Void)?

    private var clickTimer: Timer?
    private var lastClickTime: TimeInterval?
    private var dragStart: NSPoint?
    private var isDragging = false
    /// The button swallows drags once it is pressed, so the movement is followed by a
    /// global monitor instead of by `mouseDragged`, which the status item never sends.
    private var dragMonitors: [Any] = []

    /// The app's own window. `NSEvent.doubleClickInterval` is a user setting that can
    /// be nearly two seconds, and a single click has to wait it out before the panel
    /// opens.
    private static let doubleClickWindow: TimeInterval = 0.5
    /// Movement below this is hand jitter on a click, not a drag.
    private static let dragSlop: CGFloat = 4
    private static let swipeDistance: CGFloat = 12

    override func mouseDown(with event: NSEvent) {
        onSawMouseDown?(event.timestamp)
        // Screen coordinates, the space the global drag monitor reports.
        dragStart = NSEvent.mouseLocation
        isDragging = false
        startDragTracking()
        // A double click is two mouse downs close together. Never `event.clickCount`:
        // a status item reports 1 for both clicks on macOS 27.
        if let last = lastClickTime, event.timestamp - last <= Self.doubleClickWindow {
            lastClickTime = nil
            stopTimer()
            stopDragTracking()
            onClosePanel?()
            onDoubleClick?()
            return
        }
        lastClickTime = event.timestamp
        // Cancel before scheduling: assigning over the property drops the old timer
        // without stopping it, so two slow clicks would fire two timers.
        restartTimer()
        // The button starts its own mouse tracking after a click, and that loop consumes
        // the drag before any monitor or `mouseDragged` sees it. Track the drag here, in
        // our own loop, until the button comes back up.
        let start = dragStart
        trackDrag()
        // Belt and braces: if the loop got no events at all, the pointer may still have
        // moved. Judge it on where the button came up.
        finishDragIfPending(from: start)
    }

    private func finishDragIfPending(from start: NSPoint?) {
        guard dragStart != nil else { return }
        if let start, !isDragging, dragStart != nil {
            let point = NSEvent.mouseLocation
            if abs(point.x - start.x) > Self.dragSlop || abs(point.y - start.y) > Self.dragSlop {
                isDragging = true
                stopTimer()
                onSawDrag?()
            }
        }
        dragEnded()
    }

    private func trackDrag() {
        // `NSWindow.nextEvent(matching:)` answers at once when nothing is queued, so the
        // first version of this loop exited before the drag had happened. This one waits
        // in the event tracking mode until the button comes back up.
        let mask: NSEvent.EventTypeMask = [.leftMouseDragged, .leftMouseUp]
        while let next = NSApp.nextEvent(
            matching: mask,
            until: .distantFuture,
            inMode: .eventTracking,
            dequeue: true
        ) {
            onSawMouseEvent?(next.type == .leftMouseUp ? "up" : "dragged")
            if next.type == .leftMouseUp {
                dragEnded()
                return
            }
            dragMoved()
        }
    }

    override func mouseDragged(with event: NSEvent) {
        dragMoved()
    }

    override func mouseUp(with event: NSEvent) {
        dragEnded()
    }

    override func rightMouseDown(with event: NSEvent) {
        lastClickTime = nil
        stopTimer()
        onTogglePanel?()
    }

    private func startDragTracking() {
        stopDragTracking()
        // Two pairs, because a global monitor only sees events that go to another app.
        // A drag that starts on our own status item belongs to us, and only the local
        // monitor sees it.
        let globalMoved = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDragged]) { [weak self] _ in
            Task { @MainActor in self?.dragMoved() }
        }
        let globalEnded = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseUp]) { [weak self] _ in
            Task { @MainActor in self?.dragEnded() }
        }
        let localMoved = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDragged]) { [weak self] event in
            Task { @MainActor in self?.dragMoved() }
            return event
        }
        let localEnded = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseUp]) { [weak self] event in
            Task { @MainActor in self?.dragEnded() }
            return event
        }
        dragMonitors = [globalMoved, globalEnded, localMoved, localEnded].compactMap { $0 }
    }

    private func stopDragTracking() {
        for monitor in dragMonitors { NSEvent.removeMonitor(monitor) }
        dragMonitors.removeAll()
    }

    private func dragMoved() {
        guard let start = dragStart, !isDragging else { return }
        let point = NSEvent.mouseLocation
        guard abs(point.x - start.x) > Self.dragSlop || abs(point.y - start.y) > Self.dragSlop else {
            return
        }
        // A swipe must never open the menu on its way past the half second mark.
        isDragging = true
        lastClickTime = nil
        stopTimer()
        onSawDrag?()
    }

    private func dragEnded() {
        defer {
            dragStart = nil
            isDragging = false
            stopDragTracking()
        }
        guard isDragging, let start = dragStart else { return }
        let point = NSEvent.mouseLocation
        let dx = abs(point.x - start.x)
        let dy = start.y - point.y
        if dy >= Self.swipeDistance, dx < dy {
            onSwipeDown?()
        }
    }

    private func restartTimer() {
        stopTimer()
        clickTimer = Timer.scheduledTimer(
            timeInterval: Self.doubleClickWindow,
            target: self,
            selector: #selector(clickTimerFired),
            userInfo: nil,
            repeats: false
        )
    }

    private func stopTimer() {
        clickTimer?.invalidate()
        clickTimer = nil
    }

    @objc private func clickTimerFired() {
        clickTimer = nil
        lastClickTime = nil
        onTogglePanel?()
    }
}
