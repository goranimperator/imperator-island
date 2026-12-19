import AppKit
import IslandCore
import SwiftUI
import os

@MainActor
final class IslandController {
    let panel: IslandPanel
    let content: IslandContentView
    let model: IslandModel
    let rowSwipe = RowSwipeInput()
    let displaySeconds: () -> Int
    let visibleRows: () -> Int
    /// Every event monitor the island uses, alive only while the island is on screen. A
    /// global monitor wakes the app for each matching event anywhere on the Mac, and the
    /// mouse moves constantly, so nothing here may outlive the island.
    lazy var monitors = MonitorScope(
        install: { [unowned self] in self.makeMonitors() },
        remove: { NSEvent.removeMonitor($0) }
    )
    var closing = false
    var closeTask: Task<Void, Never>?
    var collapseTask: Task<Void, Never>?
    var snapTask: Task<Void, Never>?
    /// Runs only while the window moves or snaps: the frame clock for the lift, the pointer
    /// test while the island moves under a still pointer, and the clip check.
    var assertionLink: CADisplayLink?
    var presentationScreen: NSScreen?
    var scheduledItemID: IslandModel.Item.ID?
    var scheduledExpanded = false
    /// The last measured height of the list. A collapse to the pill still needs the
    /// panel to hold the list while its content shrinks.
    var lastExpandedHeight: CGFloat?
    var contentHeight: CGFloat = 0
    let logger = Logger(subsystem: AppIdentity.bundleIdentifier, category: "island")
    let hitLogger = Logger(subsystem: AppIdentity.bundleIdentifier, category: "hit")
    var isTrackingPointer = false
    /// When the current countdown would end, and what is left of it while the pointer
    /// rests on the form. Hovering pauses the countdown so a click has time to land.
    var countdownDeadline: Date?
    var pausedRemaining: TimeInterval?
    /// How much hover time one presentation may use in total. Without a cap a pointer
    /// left on the pill, or a pointer that keeps coming back, would keep the island up
    /// forever.
    let hoverPauseLimit: TimeInterval = 10
    var hoverLimitTask: Task<Void, Never>?
    /// What is left of the hover budget. It belongs to the presentation, not to a single
    /// hover, so four quick visits cannot buy forty seconds.
    var hoverBudget: TimeInterval = 0
    var pauseStartedAt: Date?

    /// Fixed for as long as the island is up, so a moving pointer cannot drag it
    /// between displays halfway through an animation.
    var currentScreen: NSScreen? {
        if let presentationScreen,
           NSScreen.screens.contains(where: { $0 === presentationScreen }) {
            return presentationScreen
        }
        presentationScreen = ScreenGeometry.active
        return presentationScreen
    }

    /// The collapsed banner's height depends on its text, so it is measured by laying the
    /// real view out offscreen, which is the expensive part of a size change. The result
    /// only depends on which item is showing and the width, so it is kept until one of
    /// those changes. The list needs no probe: its height is arithmetic on the rows.
    struct MeasurementKey: Equatable {
        let itemID: IslandModel.Item.ID
        let width: CGFloat
    }

    var heightCache: (key: MeasurementKey, height: CGFloat)?

    /// Every banner is the same width, so a long notification is cut with an ellipsis
    /// instead of widening the island.
    var measuredCollapsedWidth: CGFloat { IslandLayout.bannerWidth }

    var targetWidth: CGFloat {
        switch model.phase {
        case .expanded: return IslandLayout.listWidth
        default: return measuredCollapsedWidth
        }
    }

    var targetHeight: CGFloat {
        // The open list is as tall as its rows say, with or without an item showing.
        if model.phase == .expanded { return ceil(model.listWindowHeight) }
        guard let item = model.item else { return IslandMetrics.collapsedHeight }
        let key = MeasurementKey(itemID: item.id, width: targetWidth)
        if let cache = heightCache, cache.key == key { return cache.height }
        let height = measuredContentHeight(fallback: IslandMetrics.collapsedHeight)
        heightCache = (key, height)
        return height
    }

    /// Measures the real SwiftUI content offscreen, so the panel is exactly as tall
    /// as the text needs and never carries empty space.
    func measuredContentHeight(fallback: CGFloat) -> CGFloat {
        let probe = NSHostingView(rootView: IslandContent(model: model).frame(width: targetWidth))
        probe.layoutSubtreeIfNeeded()
        let height = probe.fittingSize.height
        guard height > 1 else { return fallback }
        return ceil(height)
    }

    init(model: IslandModel, displaySeconds: @escaping () -> Int, visibleRows: @escaping () -> Int) {
        self.model = model
        self.displaySeconds = displaySeconds
        self.visibleRows = visibleRows
        self.panel = IslandPanel(
            contentRect: NSRect(x: 0, y: 0, width: IslandMetrics.collapsedWidth, height: IslandMetrics.collapsedHeight),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        self.content = IslandContentView(rootView: IslandView(model: model))
        model.onContentHeight = { [weak self] height in
            self?.contentHeight = height
        }
        configure()
    }

    func configure() {
        panel.isFloatingPanel = true
        // One step above the menu level. `.statusBar` sits under `.popUpMenu`, and the
        // island was drawn behind the app's own settings window, which cut the pill in
        // half at that window's edge.
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        panel.isReleasedWhenClosed = false
        // Without this the panel refuses to shrink below the hosting view's
        // content size, and the entry looks like a full width pill sliding in
        // from the side instead of one growing out of the top centre.
        panel.contentMinSize = NSSize(width: 0, height: 0)
        panel.minSize = NSSize(width: 0, height: 0)
        panel.contentView = content
        panel.acceptsMouseMovedEvents = true
        content.onPointerMoved = { [weak self] in self?.updatePointerHit() }
        // The controller lives as long as the app, so this observer is never removed.
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.screenParametersChanged() }
        }
        content.handlePillClicks(
            isCollapsed: { [weak model] in model?.phase == .collapsed },
            onClick: { [weak self] count in
                guard let self else { return }
                // One line per click: the manual gate can read the count out of the log
                // instead of guessing whether the double click landed.
                self.logger.info("pill click \(count)")
                self.model.handleClick(clickCount: count)
            }
        )
        content.handleHitShape(isExpanded: { [weak model] in model?.phase == .expanded })

        panel.onEscape = { [weak self] in
            guard let self else { return }
            self.logger.info("dismiss: escape")
            self.dismissIsland()
        }
        panel.onScrollClose = { [weak self] in
            guard let self else { return }
            // A scroll inside the open list belongs to the list and never closes it.
            // Closing is a click outside, Escape, or a scroll up in the menu bar.
            guard self.model.phase != .expanded else { return }
            self.logger.info("dismiss: swipe up")
            self.dismissIsland()
        }
        panel.onRowSwipe = { [weak self] event in
            guard let self else { return false }
            return self.rowSwipe.handle(event, model: self.model, in: self.content.hostingView)
        }
        panel.onScrollExpand = { [weak self] in
            guard let self else { return }
            // Only the banner opens on a scroll. In the open list a scroll moves the rows.
            guard self.model.phase == .collapsed else { return }
            self.model.expand()
        }
        hidePanel()
    }

    /// The only path that takes the panel off screen. The flag must never survive the
    /// panel: an ignoring window that comes back would be invisible to the mouse until
    /// the next pointer update, and that update may never come if nothing moves.
    func hidePanel() {
        stopAssertions()
        stopPointerTracking()
        // The countdown is cancelled here as well as in beginClose, so no path off the
        // screen can leave a paused countdown behind. A leftover pause would mean the
        // next pill started with time already missing, or no longer dismissed at all.
        cancelCollapse()
        panel.ignoresMouseEvents = false
        panel.orderOut(nil)
        // The layer must not keep the exit state while the panel is down: a later show
        // that forgot to set its own start frame would then draw an invisible island.
        // This runs after the panel is off screen, so the reset is never drawn.
        content.setPresented(scale: 1, opacity: 1)
    }

    func reactToModel() {
        // An expanded list with no rows is still something to show: the menu bar
        // gesture opens it whether or not a notification is waiting.
        guard model.item != nil || model.phase == .expanded, model.phase != .hidden else {
            cancelCollapse()
            beginClose()
            return
        }
        // The user asked for it to go. A row that leaves the queue during the fade, which is
        // what a click on the sender's own window causes, must not bring it back.
        if closing, model.isDismissing { return }
        // Opening the list while the pill is on its way out must cancel that exit.
        // Without this the pending close finished anyway and swapped in the next pill,
        // so an expand made a moment too late looked like it was ignored.
        if model.phase == .expanded {
            // A close that is cut short here had already faded the island towards
            // nothing and set its model scale to 0. The list is still on screen, so the
            // glass goes back to full size and full opacity. Without this the window
            // stayed open and empty until the next click outside.
            if closing {
                // Back to full size and strength from where the shrink had got to, not from
                // a jump: the running exit animations are replaced, not painted over.
                content.animateScale(to: 1, duration: IslandMotion.duration, fade: (from: nil, to: 1))
            }
            closeTask?.cancel()
            closeTask = nil
            closing = false
        }
        let wasHidden = !panel.isVisible || closing
        closing = false
        closeTask?.cancel()
        closeTask = nil
        // The screen is chosen before anything is measured against it: the list cap below
        // and the placement further down must both be for the screen the island opens on,
        // not for the one it was last on.
        if wasHidden { presentationScreen = ScreenGeometry.active }
        let desiredWidth = targetWidth
        updateListCap()
        let desiredHeight = targetHeight
        let expandedNow = model.phase == .expanded
        // A row that leaves the open list is still drawn collapsing for the length of the
        // morph, and the Clear all button glides up with it, so the window keeps the height it
        // had until the snap.
        let heldHeight = expandedNow ? lastExpandedHeight : nil
        if expandedNow { lastExpandedHeight = desiredHeight }
        if scheduledItemID != model.item?.id || scheduledExpanded != expandedNow {
            scheduledItemID = model.item?.id
            scheduledExpanded = expandedNow
            scheduleCollapse()
        }

        if wasHidden {
            // Present: the panel takes the content's size at once and the content
            // scales up from the top centre. The window is never resized per frame.
            snapTask?.cancel()
            snapTask = nil
            // The window takes the content size before the content knows it, so the
            // first drawn frame is already at the right width in the right frame.
            model.contentWidth = desiredWidth
            place(width: desiredWidth, height: desiredHeight)
            panel.hasShadow = model.phase != .expanded
            panel.invalidateShadow()
            // The entry starts at the width in `IslandMotion.entryStartWidth`, never at
            // zero: a dot that grows read as a drop in, not as a pill coming up. The fade
            // hides the first frames, when the glass is still narrow.
            let entryStart = restingScale(width: desiredWidth)
            content.setPresented(scale: entryStart, opacity: 0)
            let lift = Self.reduceMotion ? 0 : IslandMotion.entryLift
            // The lift is a window move, not a layer move. The panel is exactly the size
            // of the content, so a layer lifted 10 pt had its top cut off by the window
            // edge and the movement could not be seen.
            let restY = panel.frame.origin.y
            panel.setFrameOrigin(NSPoint(x: panel.frame.origin.x, y: restY + lift))
            panel.orderFrontRegardless()
            takeKeyboardForList()
            startPointerTracking()
            startAssertions()
            content.animateScale(
                to: 1,
                from: entryStart,
                duration: IslandMotion.pillInDuration,
                fade: (from: 0, to: 1)
            )
            slidePanel(toY: restY, duration: IslandMotion.pillInDuration)
            logger.info("island shown, monitors \(self.monitors.count)")
            return
        }

        // Room for both states before the content starts moving, then a snap to the
        // state it ended in. The content animates inside the roomier window, so the
        // window itself never follows a spring.
        takeKeyboardForList()
        let union = unionSize(targetHeight: desiredHeight, expandedNow: expandedNow, holding: heldHeight)
        place(width: union.width, height: union.height)
        panel.hasShadow = false
        // Only now, with the window already at its union size, may the content change
        // width. Setting it first drew a frame of the new width inside the old, narrower
        // window: 62 pt too wide on each side, clipped, which read as the island being
        // dragged in from one edge.
        model.contentWidth = desiredWidth
        scheduleSnap(width: desiredWidth, height: desiredHeight)
    }

    /// The open list takes the keyboard, so Escape closes it. The panel does not activate this
    /// app, and the app in front gets the keyboard back when the list closes. A banner comes
    /// up by itself and never takes it: the next key pressed belongs to what is being written.
    func takeKeyboardForList() {
        guard model.phase == .expanded, !panel.isKeyWindow else { return }
        panel.makeKey()
    }

    /// How tall the open list may be: as many rows as Settings says, whatever the screen.
    /// The screen only limits it when that many rows would not fit under the menu bar.
    func updateListCap() {
        guard model.phase == .expanded else { return }
        let screenRoom = ScreenGeometry.maxWindowHeight(on: currentScreen)
        model.listMaxHeight = max(
            IslandLayout.maxListHeight(visibleRows: 1),
            min(IslandLayout.maxListHeight(visibleRows: visibleRows()), screenRoom)
        )
    }

    /// A display came or went, the resolution changed or the menu bar was set to hide.
    /// The list has no timeout, so it can be open through any of them: it is measured and
    /// placed again for the screen as it is now.
    func screenParametersChanged() {
        guard panel.isVisible, !closing, model.item != nil || model.phase == .expanded else { return }
        updateListCap()
        heightCache = nil
        place(width: targetWidth, height: targetHeight)
    }

    /// Read at each use, so a change in System Settings applies to the next banner.
    static var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// The scale that draws the island `IslandMotion.entryStartWidth` points wide, used
    /// at both ends of a presentation. A pill narrower than that starts full size, so it
    /// never begins or ends wider than it is. With Reduce Motion it only fades.
    func restingScale(width: CGFloat) -> CGFloat {
        guard width > 1, !Self.reduceMotion else { return 1 }
        return min(1, IslandMotion.entryStartWidth / width)
    }

    /// The window during a morph: wide enough for the wider state and tall enough for
    /// the taller one, from the values in `IslandLayout`.
    func unionSize(targetHeight: CGFloat, expandedNow: Bool, holding: CGFloat? = nil) -> CGSize {
        let collapsed = CGSize(width: measuredCollapsedWidth, height: IslandMetrics.collapsedHeight)
        let expandedHeight: CGFloat
        if expandedNow {
            expandedHeight = max(targetHeight, holding ?? 0)
        } else {
            // Collapsing: the list is gone from the model, so its last measured height
            // is what the window must still hold while the content shrinks.
            expandedHeight = lastExpandedHeight ?? ceil(model.listWindowHeight)
        }
        let expanded = CGSize(
            width: IslandLayout.listWidth,
            height: expandedHeight
        )
        return IslandGeometry.unionSize(collapsed: collapsed, expanded: expanded)
    }

    /// Snaps the window to the state it ended in, without animation, once the content
    /// has had its 0.30 s.
    func scheduleSnap(width: CGFloat, height: CGFloat) {
        snapTask?.cancel()
        startAssertions()
        snapTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(IslandGeometry.snapDelay))
            guard let self, !Task.isCancelled else { return }
            // Done: the frame clock may stop once this has run, and nothing is pending.
            defer { self.snapTask = nil }
            guard self.model.item != nil || self.model.phase == .expanded else { return }
            self.place(width: width, height: height)
            // A transparent window paints no shadow of its own shape, so AppKit drew one
            // around the whole empty rectangle: a black blob behind the list. Only the
            // pill, which is filled glass edge to edge, may carry a shadow.
            self.panel.hasShadow = self.model.phase != .expanded
            self.panel.invalidateShadow()
        }
    }

    /// Scales back into the top centre point before the panel leaves the screen,
    /// so the exit is the exact reverse of the entry.
    /// Every dismissal goes through the same exit: the content stays on screen for the
    /// shrink and the item leaves the model only once the panel is down. Clearing it
    /// first emptied the hosted tree mid animation and the island vanished.
    func dismissIsland() {
        // A close already under way finishes on its own. Dismissing the model now would
        // empty the island in the middle of its shrink.
        if closing { return }
        if panel.isVisible {
            beginClose(dismissing: true)
        } else {
            model.dismiss()
        }
    }

    /// Scroll up in the menu bar. Closing the list is the same path as a click
    /// outside. False when no list is open, so a single pill keeps its own swipe.
    func dismissOpenList() -> Bool {
        guard model.phase == .expanded else { return false }
        dismissIsland()
        return true
    }

    func beginClose(dismissing: Bool = false) {
        guard panel.isVisible, !closing else { return }
        closing = true
        if dismissing { model.beginDismiss() }
        scheduledItemID = nil
        scheduledExpanded = false
        cancelCollapse()
        snapTask?.cancel()
        snapTask = nil
        // The exit is the reverse of the entry: the island shrinks to the same readable
        // width, lifts the same 10 pt and fades out there. Shrinking to zero read as the
        // pill being sucked into the menu bar. An open list leaves the same way, from
        // its own width.
        content.animateScale(
            to: restingScale(width: model.contentWidth),
            duration: IslandMotion.duration,
            fade: (from: nil, to: 0)
        )
        // The lift goes up from where the window is heading, not from where the phase says it
        // rests: a list that was cleared has already left the expanded phase, and its
        // window sits at the menu bar's edge, not a margin below it.
        let baseY = panelSlide?.toY ?? panel.frame.origin.y
        let lift = Self.reduceMotion ? 0 : IslandMotion.entryLift
        slidePanel(toY: baseY + lift, duration: IslandMotion.duration)
        closeTask?.cancel()
        // The panel leaves exactly when the shrink ends, so the whole exit is 0.30 s.
        let settle = IslandMotion.duration
        closeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(settle))
            guard let self, !Task.isCancelled else { return }
            self.hidePanel()
            self.closing = false
            if dismissing { self.model.dismiss() }
            // Only now, with the panel off screen, may the next item come up. The
            // short beat keeps the close and the entry from landing in the same
            // frame, which read as a flicker instead of two separate islands.
            try? await Task.sleep(for: .milliseconds(60))
            guard !Task.isCancelled else { return }
            self.model.presentNext()
        }
    }

    // MARK: - Frame clock

    /// While the window moves or snaps, every frame does three things: steps the lift,
    /// tests the pointer against the form (the island can move under a still pointer),
    /// and checks that the window holds the content it is showing. A clip is invisible in
    /// a screenshot and obvious here: it means the union frame was too small or the snap
    /// came too early. The clock stops by itself when nothing is moving, so a banner at
    /// rest or an open list costs no frame callbacks at all.
    func startAssertions() {
        guard assertionLink == nil, let view = panel.contentView else { return }
        let link = view.displayLink(target: self, selector: #selector(assertionTick))
        link.add(to: .main, forMode: .common)
        assertionLink = link
    }

    func stopAssertions() {
        assertionLink?.invalidate()
        assertionLink = nil
    }

    #if PROBES
    /// Read once: the tick runs on every frame while the window moves, and scanning the
    /// argument list there was work for nothing.
    static let probeMorph = ProcessInfo.processInfo.arguments.contains("--probe-morph")
    #endif

    @objc private func assertionTick() {
        guard panel.isVisible else { return }
        advancePanelSlide()
        updatePointerHit()
        #if PROBES
        // `presentedScale` asks Core Animation for a copy of the presentation layer, so
        // it is only read when the probe is on. The clip check below needs no scale.
        if Self.probeMorph {
            let scale = content.presentedScale
            let originY = panel.frame.origin.y
            if abs(scale - lastLoggedScale) > 0.15 || abs(originY - lastLoggedOriginY) > 0.5 {
                lastLoggedScale = scale
                lastLoggedOriginY = originY
                print(String(format: "probe scale %.2f y %.1f", scale, originY))
            }
        }
        #endif
        let content = CGSize(width: model.contentWidth, height: contentHeight)
        if content.height > 1, !IslandGeometry.holds(content: content, in: panel.frame.size) {
            logger.error(
                "morph clip: window \(Int(self.panel.frame.width))x\(Int(self.panel.frame.height)), content \(Int(content.width))x\(Int(content.height))"
            )
        }
        // Nothing moving and no snap waiting: the next change starts the clock again.
        if panelSlide == nil, snapTask == nil { stopAssertions() }
    }

    // MARK: - Geometry

    /// Moves the panel to a size, keeping the content's top edge where it was. AppKit
    /// may clamp the requested size, so the width is re-centred afterwards.
    func place(width: CGFloat, height: CGFloat) {
        guard let screen = currentScreen else { return }
        // A morph sets the frame outright, so a lift still in flight must not fight it.
        panelSlide = nil
        let bounds = screen.frame
        let size = NSSize(width: max(0, width), height: max(0, height))
        let rect = NSRect(
            x: bounds.midX - size.width / 2,
            y: restOriginY(height: size.height) ?? bounds.maxY,
            width: size.width,
            height: size.height
        )
        panel.setFrame(rect, display: true)
        if abs(panel.frame.width - size.width) > 0.5 {
            panel.setFrameOrigin(NSPoint(x: bounds.midX - panel.frame.width / 2, y: panel.frame.origin.y))
        }
        // SwiftUI otherwise lays the tree out a run loop turn after the window changed
        // size, so one frame draws the old window's geometry: the content sat 26 pt too
        // far right on entry and 62 pt too wide on each side during the morph, clipped
        // by the narrower window. Forcing the layout here keeps every drawn frame the
        // same width as the content it shows.
        panel.contentView?.layoutSubtreeIfNeeded()
    }

    /// Where the top of the window sits at rest: under the menu bar, `topMargin` below
    /// it. The entry starts `entryLift` above this line.
    func restOriginY(height: CGFloat) -> CGFloat? {
        guard let screen = currentScreen else { return nil }
        let topInset = ScreenGeometry.menuBarHeight(of: screen)
        // The open list reaches the bar's bottom edge and cuts rows there; its first row is
        // moved down by padding inside the content instead.
        let margin = model.phase == .expanded ? 0 : IslandMetrics.topMargin
        return screen.frame.maxY - topInset - margin - height
    }

    /// A window move in progress. This is how the island lifts and drops: a layer
    /// transform cannot do it, because the panel is exactly the content's size and clips
    /// what is drawn above its top edge. `NSAnimationContext` was tried first and moved
    /// nothing, so the frame is stepped from the display link on the island's own curve.
    struct PanelSlide {
        let fromY: CGFloat
        let toY: CGFloat
        let start: Date
        let duration: TimeInterval
    }

    func slidePanel(toY y: CGFloat, duration: TimeInterval) {
        logger.info("slide \(Int(self.panel.frame.origin.y), privacy: .public) to \(Int(y), privacy: .public)")
        panelSlide = PanelSlide(fromY: panel.frame.origin.y, toY: y, start: .now, duration: duration)
        startAssertions()
    }

    /// One step of the lift, on the same clock and curve as the layer animation.
    func advancePanelSlide() {
        guard let slide = panelSlide else { return }
        let elapsed = Date.now.timeIntervalSince(slide.start)
        guard elapsed < slide.duration else {
            panelSlide = nil
            movePanel(toY: slide.toY)
            return
        }
        let progress = IslandMotion.progress(at: elapsed, duration: slide.duration)
        movePanel(toY: slide.fromY + (slide.toY - slide.fromY) * progress)
    }

    func movePanel(toY y: CGFloat) {
        guard abs(panel.frame.origin.y - y) > 0.01 else { return }
        panel.setFrameOrigin(NSPoint(x: panel.frame.origin.x, y: y))
    }

    #if PROBES
    /// The window frame and where the content sits inside it.
    var probeGeometry: (frame: NSRect, hosting: NSRect, contentWidth: CGFloat, scale: CGFloat) {
        (panel.frame, content.hostingFrame, model.contentWidth, content.presentedScale)
    }

    var lastLoggedScale: CGFloat = 1
    var lastLoggedOriginY: CGFloat = 0
    #endif
    var panelSlide: PanelSlide?
}
