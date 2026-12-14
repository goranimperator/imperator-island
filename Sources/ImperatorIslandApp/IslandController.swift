import AppKit
import IslandCore
import SwiftUI
import os

final class IslandPanel: EscapablePanel {
    var onScrollClose: (() -> Void)?
    var onScrollExpand: (() -> Void)?

    /// Liquid Glass draws its lit, refracting look only in a window that has an active
    /// appearance, which AppKit gives windows of the frontmost app. The island belongs to
    /// an accessory app that is almost never frontmost, so by default its glass is drawn
    /// flat and frosted. These are the questions AppKit and the glass ask the window about
    /// it (private selectors); answering yes keeps the glass lit without taking the
    /// keyboard from the app the user is in. If a later macOS stops asking, the glass just
    /// falls back to the frosted look.
    @objc(_hasActiveAppearance) func islandHasActiveAppearance() -> Bool { true }
    @objc(_hasActiveAppearanceIgnoringKeyFocus) func islandHasActiveAppearanceIgnoringKeyFocus() -> Bool { true }

    private let logger = Logger(subsystem: AppIdentity.bundleIdentifier, category: "hit")

    /// Every click that reaches the window at all. A click that is missing from here did
    /// not reach the island, and one that stops here was swallowed by the hit test.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown {
            logger.info(
                "panel got mouseDown \(Int(event.locationInWindow.x)),\(Int(event.locationInWindow.y)) ignoresMouse \(self.ignoresMouseEvents, privacy: .public)"
            )
        }
        super.sendEvent(event)
    }

    /// One swipe is dozens of events. The action must fire once per gesture, and the
    /// inertia after the fingers lift must never fire it again; `ScrollGesture` holds
    /// that rule, the same one the menu bar reads its swipes through.
    private var scroll = ScrollGesture()

    /// Two finger swipe on the island. Normalised so the sign always means the
    /// same physical direction, whatever the natural scrolling setting does to the
    /// raw deltas: swipe up dismisses, swipe down opens the list.
    override func scrollWheel(with event: NSEvent) {
        switch scroll.feed(event) {
        case .dismiss: onScrollClose?()
        case .expand: onScrollExpand?()
        case nil: break
        }
        super.scrollWheel(with: event)
    }
}

/// The island lives in a non activating panel, so the first click into it usually
/// only brings the window forward and never reaches SwiftUI. Answering yes here
/// delivers that first click to the hosted content, which is what makes one click
/// open the app instead of two.
final class IslandHostingView: NSHostingView<IslandView> {
    /// True while the island shows the pill. Clicks are only taken over in that state;
    /// the list's rows and the Clear all button stay SwiftUI buttons.
    var isCollapsed: () -> Bool = { false }
    var isExpanded: () -> Bool = { false }
    var onPillClick: (Int) -> Void = { _ in }

    private let logger = Logger(subsystem: AppIdentity.bundleIdentifier, category: "hit")

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// Nil outside the visible form. Say no here and the click is not ours at all, which
    /// is what lets a click on the transparent corner of the window reach the app
    /// behind instead of landing on an invisible island.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = superview.map { convert(point, from: $0) } ?? point
        let inside = IslandHitShape.contains(point: local, in: bounds, expanded: isExpanded(), flipped: isFlipped)
        // Only clicks are logged. hitTest also runs for pointer moves, and one line per
        // move would bury the thing this log exists to show.
        if NSApp.currentEvent?.type == .leftMouseDown {
            logger.info("hitTest \(inside ? "accepted" : "refused", privacy: .public) at \(Int(local.x)),\(Int(local.y)) in \(Int(self.bounds.width))x\(Int(self.bounds.height))")
        }
        guard inside else { return nil }
        return super.hitTest(point)
    }

    /// `NSEvent.clickCount` is the only reliable reading of a double click. A SwiftUI
    /// tap gesture sees a sequence of taps and decides for itself when it is done,
    /// which turned a fast double click into one open instead of the list.
    override func mouseDown(with event: NSEvent) {
        guard isCollapsed() else {
            super.mouseDown(with: event)
            return
        }
        onPillClick(event.clickCount)
    }
}

/// AppKit resizes a panel's content view, but `NSHostingView` keeps laying the
/// SwiftUI tree out at its own idea of the size. Forcing the hosted view to the
/// container's bounds on every layout keeps the island at the top of the window.
final class IslandContentView: NSView {
    private let hosting: IslandHostingView
    /// Called when the pointer moves over the island's window, enters it or leaves it. The
    /// global monitors see moves that go to other apps; this sees the ones that land here,
    /// so the form test follows the pointer without a timer.
    var onPointerMoved: (() -> Void)?
    private var pointerArea: NSTrackingArea?

    init(rootView: IslandView) {
        self.hosting = IslandHostingView(rootView: rootView)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        hosting.frame = bounds
        hosting.autoresizingMask = [.width, .height]
        addSubview(hosting)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let pointerArea { removeTrackingArea(pointerArea) }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.activeAlways, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        pointerArea = area
    }

    override func mouseMoved(with event: NSEvent) { onPointerMoved?() }
    override func mouseEntered(with event: NSEvent) { onPointerMoved?() }
    override func mouseExited(with event: NSEvent) { onPointerMoved?() }

    override func layout() {
        super.layout()
        hosting.frame = bounds
        // The whole island, glass included, is scaled by one layer transform around
        // the top centre. Scaling in SwiftUI left the glass at its full size while the
        // text inside moved, which read as the content sliding out of the pill.
        guard let layer = hosting.layer else { return }
        layer.anchorPoint = CGPoint(x: 0.5, y: 1)
        layer.position = CGPoint(x: bounds.midX, y: bounds.maxY)
    }

    /// Draws the island at one scale and one opacity, with no animation. Used for the
    /// frame an entry starts from, and to put the layer back to neutral after an exit.
    fileprivate func setPresented(scale: CGFloat, opacity: Float) {
        // A running shrink or fade would keep drawing over the values set here, then
        // jump back when it ended.
        hosting.layer?.removeAnimation(forKey: "islandScale")
        hosting.layer?.removeAnimation(forKey: "islandFade")
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        hosting.layer?.transform = CATransform3DMakeScale(scale, scale, 1)
        hosting.layer?.opacity = opacity
        CATransaction.commit()
    }

    /// The one animation of the whole island: scale, plus a fade when one is given. The
    /// entry passes both ends of the fade and the exit only its end.
    /// `start` is only given by an entry, which has to begin at the entry scale even
    /// when a layout has already reset the layer to full size. Otherwise the animation
    /// starts where the eye already sees it, so a close that lands mid entry continues
    /// from the presented scale. The vertical lift is not here: it is a window move,
    /// because the panel clips anything drawn above its own top edge.
    fileprivate func animateScale(
        to scale: CGFloat,
        from start: CGFloat? = nil,
        duration: TimeInterval,
        fade: (from: Float?, to: Float)? = nil
    ) {
        guard let layer = hosting.layer else { return }
        let from = start ?? (layer.presentation()?.value(forKeyPath: "transform.scale") as? CGFloat) ?? 1
        let animation = CABasicAnimation(keyPath: "transform.scale")
        animation.fromValue = from
        animation.toValue = scale
        animation.duration = duration
        animation.timingFunction = Self.timingFunction
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.transform = CATransform3DMakeScale(scale, scale, 1)
        layer.add(animation, forKey: "islandScale")
        if let fade {
            // An entry that is cut short by a close must fade from what the eye can
            // see, so a missing start is read from the presentation layer.
            let fadeAnimation = CABasicAnimation(keyPath: "opacity")
            fadeAnimation.fromValue = fade.from ?? layer.presentation()?.opacity ?? layer.opacity
            fadeAnimation.toValue = fade.to
            fadeAnimation.duration = duration
            fadeAnimation.timingFunction = Self.timingFunction
            layer.opacity = fade.to
            layer.add(fadeAnimation, forKey: "islandFade")
        }
        CATransaction.commit()
    }

    /// One curve for the glass and the window, in both SwiftUI and Core Animation.
    fileprivate static var timingFunction: CAMediaTimingFunction {
        CAMediaTimingFunction(
            controlPoints: Float(IslandMotion.controlPoint1.x),
            Float(IslandMotion.controlPoint1.y),
            Float(IslandMotion.controlPoint2.x),
            Float(IslandMotion.controlPoint2.y)
        )
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func handlePillClicks(isCollapsed: @escaping () -> Bool, onClick: @escaping (Int) -> Void) {
        hosting.isCollapsed = isCollapsed
        hosting.onPillClick = onClick
    }

    func handleHitShape(isExpanded: @escaping () -> Bool) {
        hosting.isExpanded = isExpanded
    }

    /// Where the hosted SwiftUI tree actually sits inside the window, for the morph
    /// probe: the window being centred says nothing about the content being centred.
    var hostingFrame: NSRect { hosting.frame }

    /// The scale the island is being drawn at right now, mid animation included.
    var presentedScale: CGFloat {
        (hosting.layer?.presentation()?.value(forKeyPath: "transform.scale") as? CGFloat) ?? 1
    }
}

@MainActor
final class IslandController {
    private let panel: IslandPanel
    private let content: IslandContentView
    private let model: IslandModel
    private let displaySeconds: () -> Int
    private let visibleRows: () -> Int
    /// Every event monitor the island uses, alive only while the island is on screen. A
    /// global monitor wakes the app for each matching event anywhere on the Mac, and the
    /// mouse moves constantly, so nothing here may outlive the island.
    private lazy var monitors = MonitorScope(
        install: { [unowned self] in self.makeMonitors() },
        remove: { NSEvent.removeMonitor($0) }
    )
    private var closing = false
    private var closeTask: Task<Void, Never>?
    private var collapseTask: Task<Void, Never>?
    private var snapTask: Task<Void, Never>?
    /// Runs only while the window moves or snaps: the frame clock for the lift, the pointer
    /// test while the island moves under a still pointer, and the clip check.
    private var assertionLink: CADisplayLink?
    private var presentationScreen: NSScreen?
    private var scheduledItemID: Int64?
    private var scheduledExpanded = false
    /// The last measured height of the list. A collapse to the pill still needs the
    /// panel to hold the list while its content shrinks.
    private var lastExpandedHeight: CGFloat?
    private var contentHeight: CGFloat = 0
    private let logger = Logger(subsystem: AppIdentity.bundleIdentifier, category: "island")
    private let hitLogger = Logger(subsystem: AppIdentity.bundleIdentifier, category: "hit")
    private var isTrackingPointer = false
    /// When the current countdown would end, and what is left of it while the pointer
    /// rests on the form. Hovering pauses the countdown so a click has time to land.
    private var countdownDeadline: Date?
    private var pausedRemaining: TimeInterval?
    /// How much hover time one presentation may use in total. Without a cap a pointer
    /// left on the pill, or a pointer that keeps coming back, would keep the island up
    /// forever.
    private let hoverPauseLimit: TimeInterval = 10
    private var hoverLimitTask: Task<Void, Never>?
    /// What is left of the hover budget. It belongs to the presentation, not to a single
    /// hover, so four quick visits cannot buy forty seconds.
    private var hoverBudget: TimeInterval = 0
    private var pauseStartedAt: Date?

    /// The screen the user is on: the one under the pointer, falling back to the
    /// focused screen. `NSScreen.main` alone put the island on whichever display
    /// owned focus, not the one being used.
    private var activeScreen: NSScreen? {
        let point = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.contains(point) } ?? NSScreen.main
    }

    /// Fixed for as long as the island is up, so a moving pointer cannot drag it
    /// between displays halfway through an animation.
    private var currentScreen: NSScreen? {
        if let presentationScreen,
           NSScreen.screens.contains(where: { $0 === presentationScreen }) {
            return presentationScreen
        }
        presentationScreen = activeScreen
        return presentationScreen
    }

    /// The collapsed banner's height depends on its text, so it is measured by laying the
    /// real view out offscreen, which is the expensive part of a size change. The result
    /// only depends on which item is showing and the width, so it is kept until one of
    /// those changes. The list needs no probe: its height is arithmetic on the rows.
    private struct MeasurementKey: Equatable {
        let itemId: Int64
        let width: CGFloat
    }

    private var heightCache: (key: MeasurementKey, height: CGFloat)?

    /// Every banner is the same width, so a long notification is cut with an ellipsis
    /// instead of widening the island.
    private var measuredCollapsedWidth: CGFloat { IslandLayout.bannerWidth }

    private var targetWidth: CGFloat {
        switch model.phase {
        case .expanded: return IslandLayout.listWidth
        default: return measuredCollapsedWidth
        }
    }

    private var targetHeight: CGFloat {
        // The open list is as tall as its rows say, with or without an item showing.
        if model.phase == .expanded { return ceil(model.listWindowHeight) }
        guard let item = model.item else { return IslandMetrics.collapsedHeight }
        let key = MeasurementKey(itemId: item.id, width: targetWidth)
        if let cache = heightCache, cache.key == key { return cache.height }
        let height = measuredContentHeight(fallback: IslandMetrics.collapsedHeight)
        heightCache = (key, height)
        return height
    }

    /// Measures the real SwiftUI content offscreen, so the panel is exactly as tall
    /// as the text needs and never carries empty space.
    private func measuredContentHeight(fallback: CGFloat) -> CGFloat {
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

    private func configure() {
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
        panel.onScrollExpand = { [weak self] in
            guard let self else { return }
            if self.model.phase == .collapsed {
                self.model.expand()
                return
            }
            guard self.model.phase == .expanded else { return }
            // A scroll over a list that has somewhere to go scrolls the rows. Only a
            // list that fits whole gives the gesture away, and then it opens the row
            // under the pointer so the rest of the text can be read in the glass. A row
            // that is already open can always be closed again, even when opening it made
            // the list taller than it fits.
            guard !self.listIsScrollable || self.model.detailRowID != nil else { return }
            let row = self.rowUnderPointer()
            self.logger.info("detail: swipe down, row \(row ?? -1, privacy: .public)")
            self.model.toggleDetail(for: row)
        }
        hidePanel()
    }

    /// The only path that takes the panel off screen. The flag must never survive the
    /// panel: an ignoring window that comes back would be invisible to the mouse until
    /// the next pointer update, and that update may never come if nothing moves.
    private func hidePanel() {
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
        if wasHidden { presentationScreen = activeScreen }
        let desiredWidth = targetWidth
        updateListCap()
        let desiredHeight = targetHeight
        let expandedNow = model.phase == .expanded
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
            // The lift is a window move, not a layer move. The panel is exactly the size
            // of the content, so a layer lifted 10 pt had its top cut off by the window
            // edge and the movement could not be seen.
            let restY = panel.frame.origin.y
            panel.setFrameOrigin(NSPoint(x: panel.frame.origin.x, y: restY + IslandMotion.entryLift))
            panel.orderFrontRegardless()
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
        let union = unionSize(targetHeight: desiredHeight, expandedNow: expandedNow)
        place(width: union.width, height: union.height)
        panel.hasShadow = false
        // Only now, with the window already at its union size, may the content change
        // width. Setting it first drew a frame of the new width inside the old, narrower
        // window: 62 pt too wide on each side, clipped, which read as the island being
        // dragged in from one edge.
        model.contentWidth = desiredWidth
        scheduleSnap(width: desiredWidth, height: desiredHeight)
    }

    /// How tall the open list may be: as many rows as Settings says, whatever the screen.
    /// The screen only limits it when that many rows would not fit under the menu bar.
    private func updateListCap() {
        guard model.phase == .expanded else { return }
        let screenRoom = (currentScreen?.visibleFrame.height ?? 900) - 80
        model.listMaxHeight = max(
            IslandLayout.maxListHeight(visibleRows: 1),
            min(IslandLayout.maxListHeight(visibleRows: visibleRows()), screenRoom)
        )
    }

    /// A display came or went, the resolution changed or the menu bar was set to hide.
    /// The list has no timeout, so it can be open through any of them: it is measured and
    /// placed again for the screen as it is now.
    private func screenParametersChanged() {
        guard panel.isVisible, !closing, model.item != nil || model.phase == .expanded else { return }
        updateListCap()
        heightCache = nil
        place(width: targetWidth, height: targetHeight)
    }

    /// The scale that draws the island `IslandMotion.entryStartWidth` points wide, used
    /// at both ends of a presentation. A pill narrower than that starts full size, so it
    /// never begins or ends wider than it is.
    private func restingScale(width: CGFloat) -> CGFloat {
        guard width > 1 else { return 1 }
        return min(1, IslandMotion.entryStartWidth / width)
    }

    /// The window during a morph: wide enough for the wider state and tall enough for
    /// the taller one, from the values in Sanningens siffror.
    private func unionSize(targetHeight: CGFloat, expandedNow: Bool) -> CGSize {
        let collapsed = CGSize(width: measuredCollapsedWidth, height: IslandMetrics.collapsedHeight)
        let expandedHeight: CGFloat
        if expandedNow {
            expandedHeight = targetHeight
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
    private func scheduleSnap(width: CGFloat, height: CGFloat) {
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

    /// The island closes itself after the chosen number of seconds. The timer only
    /// runs while the pill is collapsed: a list the user asked for stays until it is
    /// dismissed, and starts its countdown again if it is collapsed by hand.
    private func scheduleCollapse() {
        cancelCollapse()
        guard model.phase == .collapsed else { return }
        // A new pill gets a fresh hover budget, and only here.
        hoverBudget = hoverPauseLimit
        // The entry takes 0.30 s. Counting from the moment the pill appears would shave
        // that off the hold, so the clock starts once it has finished expanding.
        let hold = TimeInterval(AppSettings.clamp(displaySeconds()))
        startCountdown(hold + IslandMotion.pillInDuration, reason: "display time \(Int(hold)) s")
    }

    private func startCountdown(_ seconds: TimeInterval, reason: String) {
        countdownDeadline = Date.now.addingTimeInterval(seconds)
        pausedRemaining = nil
        // The hover budget is reset by `scheduleCollapse`, never here: this function also
        // runs when the budget ends a pause, and resetting it there would let the next
        // tick pause again, so the ten seconds would start over forever.
        hoverLimitTask?.cancel()
        hoverLimitTask = nil
        collapseTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard let self, !Task.isCancelled else { return }
            guard self.model.phase == .collapsed else { return }
            self.logger.info("dismiss: \(reason, privacy: .public)")
            // The item stays in the model until the panel is off screen. Clearing it
            // first emptied the hosted tree during the shrink, which reset the layer and
            // made the island vanish instead of scaling back.
            self.beginClose(dismissing: true)
        }
    }

    /// The pill may only be up for three seconds, which is not enough time to find it
    /// with the pointer and click. While the pointer rests on the form the countdown
    /// stops, and what is left of it starts again when the pointer leaves.
    private func pauseCountdown() {
        guard let deadline = countdownDeadline, collapseTask != nil, hoverBudget > 0.05 else { return }
        let remaining = max(0, deadline.timeIntervalSinceNow)
        collapseTask?.cancel()
        collapseTask = nil
        countdownDeadline = nil
        pausedRemaining = remaining
        pauseStartedAt = .now
        logger.info(
            "countdown paused, \(remaining, format: .fixed(precision: 1), privacy: .public) s left, \(self.hoverBudget, format: .fixed(precision: 1), privacy: .public) s hover budget left"
        )
        hoverLimitTask?.cancel()
        let cap = min(hoverBudget, hoverPauseLimit)
        hoverLimitTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(cap))
            guard let self, !Task.isCancelled else { return }
            // The cap is spent from the budget here, and the clock starts again with
            // whatever time the pill had left. A pointer that stays, or comes back,
            // cannot buy another pause.
            self.hoverBudget = max(0, self.hoverBudget - cap)
            self.pauseStartedAt = nil
            self.logger.info("hover budget spent, countdown resumes")
            self.resumeCountdown()
        }
    }

    /// Ends the pause, whether the pointer left or the budget ran out.
    private func resumeCountdown() {
        hoverLimitTask?.cancel()
        hoverLimitTask = nil
        if let started = pauseStartedAt {
            hoverBudget = max(0, hoverBudget - Date.now.timeIntervalSince(started))
            pauseStartedAt = nil
        }
        guard let remaining = pausedRemaining, model.phase == .collapsed else { return }
        pausedRemaining = nil
        logger.info("countdown resumed, \(remaining, format: .fixed(precision: 1), privacy: .public) s left")
        startCountdown(remaining, reason: "display time \(Int(ceil(remaining))) s after hovering")
    }

    private func cancelCollapse() {
        collapseTask?.cancel()
        collapseTask = nil
        hoverLimitTask?.cancel()
        hoverLimitTask = nil
        countdownDeadline = nil
        pausedRemaining = nil
        pauseStartedAt = nil
        hoverBudget = 0
    }

    /// Scales back into the top centre point before the panel leaves the screen,
    /// so the exit is the exact reverse of the entry.
    /// Every dismissal goes through the same exit: the content stays on screen for the
    /// shrink and the item leaves the model only once the panel is down. Clearing it
    /// first emptied the hosted tree mid animation and the island vanished.
    private func dismissIsland() {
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

    private func beginClose(dismissing: Bool = false) {
        guard panel.isVisible, !closing else { return }
        closing = true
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
        slidePanel(toY: baseY + IslandMotion.entryLift, duration: IslandMotion.duration)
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
    private func startAssertions() {
        guard assertionLink == nil, let view = panel.contentView else { return }
        let link = view.displayLink(target: self, selector: #selector(assertionTick))
        link.add(to: .main, forMode: .common)
        assertionLink = link
    }

    private func stopAssertions() {
        assertionLink?.invalidate()
        assertionLink = nil
    }

    /// Read once: the tick runs on every frame while the window moves, and scanning the
    /// argument list there was work for nothing.
    private static let probeMorph = ProcessInfo.processInfo.arguments.contains("--probe-morph")

    @objc private func assertionTick() {
        guard panel.isVisible else { return }
        advancePanelSlide()
        updatePointerHit()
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
        let content = CGSize(width: model.contentWidth, height: contentHeight)
        if content.height > 1, !IslandGeometry.holds(content: content, in: panel.frame.size) {
            logger.error(
                "morph clip: window \(Int(self.panel.frame.width))x\(Int(self.panel.frame.height)), content \(Int(content.width))x\(Int(content.height))"
            )
        }
        // Nothing moving and no snap waiting: the next change starts the clock again.
        if panelSlide == nil, snapTask == nil { stopAssertions() }
    }

    // MARK: - Pointer and hit shape

    /// The island's event monitors, installed when it comes on screen and removed when it
    /// leaves. Every handler runs on the main thread, which is where AppKit delivers
    /// monitor events, so none of them hops through a task per event.
    private func makeMonitors() -> [Any] {
        var made: [Any?] = []

        // Mouse movement needs no accessibility grant. These see the moves that go to other
        // apps; the moves that land on the island itself come through its tracking area.
        for mask in [NSEvent.EventTypeMask.mouseMoved, .leftMouseDragged] {
            made.append(NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] _ in
                self?.updatePointerHit()
            })
        }

        // A click anywhere else closes the notification, the way a banner is dismissed.
        // It never opens the app: that is the island's own click.
        made.append(NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self, self.model.item != nil || self.model.phase == .expanded else { return }
            if self.isOverForm(NSEvent.mouseLocation) { return }
            self.logger.info("dismiss: click outside the island")
            self.dismissIsland()
        })

        // A click the panel passes through lands in another app and is invisible to a
        // local monitor. This one says so, which is the difference between a missed click
        // and a click the island never saw.
        made.append(NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] _ in
            guard let self, self.panel.isVisible, self.model.item != nil else { return }
            let point = NSEvent.mouseLocation
            guard self.isOverForm(point) else { return }
            self.hitLogger.notice(
                "click passed through: \(Int(point.x)),\(Int(point.y)) reached \(self.panel.ignoresMouseEvents ? "the app behind" : "the panel", privacy: .public)"
            )
        })

        // The global monitors never see a click that lands in one of our own windows, so a
        // click in the settings window or on a transparent part of the panel needs this
        // one. It also logs every mouse down in our own app, with where it landed and
        // which form was up: the only place the gate can read the decision from.
        made.append(NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] event in
            guard let self else { return event }
            let point = NSEvent.mouseLocation
            let expanded = self.model.phase == .expanded
            let inside = self.isOverForm(point)
            self.hitLogger.info(
                "mouseDown \(Int(point.x)),\(Int(point.y)) form \(expanded ? "list" : "pill", privacy: .public) \(inside ? "inside" : "outside", privacy: .public)"
            )
            guard self.model.item != nil || self.model.phase == .expanded, event.window !== self.panel else {
                return event
            }
            self.logger.info("dismiss: click in another of our windows")
            self.dismissIsland()
            return event
        })

        return made.compactMap { $0 }
    }

    private func startPointerTracking() {
        monitors.activate()
        guard !isTrackingPointer else { return }
        isTrackingPointer = true
        updatePointerHit()
        hitLogger.info("pointer tracking on, monitors \(self.monitors.count)")
    }

    private func stopPointerTracking() {
        monitors.deactivate()
        guard isTrackingPointer else { return }
        isTrackingPointer = false
        panel.ignoresMouseEvents = false
        hitLogger.info("pointer tracking off")
    }

    /// Whether a point on screen is over the drawn island: the banner, or the open list's
    /// rows. The exact shape, with no margin: one point outside the visible edge belongs
    /// to the app behind. The margin belongs to hit testing, which only runs once a click
    /// already reached the panel.
    private func isOverForm(_ point: NSPoint, margin: CGFloat = 0) -> Bool {
        IslandHitShape.contains(
            point: point,
            in: panel.frame,
            expanded: model.phase == .expanded,
            margin: margin
        )
    }

    /// Follows the pointer: clicks pass through to the app behind everywhere outside the
    /// form, and a pointer resting on the form holds the countdown. Called when the pointer
    /// moves (global monitors for moves that go to other apps, the tracking area for moves
    /// over the island) and on every frame while the island moves under a still pointer.
    private func updatePointerHit() {
        guard isTrackingPointer, panel.isVisible else { return }
        let inside = isOverForm(NSEvent.mouseLocation)
        let shouldIgnore = !inside
        // Both calls are idempotent, so they cover the case where the island appears
        // under a pointer that was already in place.
        if inside {
            pauseCountdown()
        } else {
            resumeCountdown()
        }
        guard panel.ignoresMouseEvents != shouldIgnore else { return }
        panel.ignoresMouseEvents = shouldIgnore
        hitLogger.info("pointer \(inside ? "inside" : "outside", privacy: .public) the form, clicks \(shouldIgnore ? "pass through" : "land", privacy: .public)")
    }

    // MARK: - Geometry

    /// Moves the panel to a size, keeping the content's top edge where it was. AppKit
    /// may clamp the requested size, so the width is re-centred afterwards.
    private func place(width: CGFloat, height: CGFloat) {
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

    /// The menu bar's real height on this screen. The visible frame is what the system
    /// itself keeps clear of the bar, so it follows a taller bar or a notch without a
    /// guess; the status bar thickness is only the fallback when the bar hides itself or
    /// something else (a Dock at the top) is what the visible frame is shrunk by.
    static func menuBarHeight(of screen: NSScreen) -> CGFloat {
        let reserved = screen.frame.maxY - screen.visibleFrame.maxY
        if reserved > 0, reserved < 50 { return reserved }
        return max(screen.safeAreaInsets.top, NSStatusBar.system.thickness)
    }

    /// Where the top of the window sits at rest: under the menu bar, `topMargin` below
    /// it. The entry starts `entryLift` above this line.
    private func restOriginY(height: CGFloat) -> CGFloat? {
        guard let screen = currentScreen else { return nil }
        let topInset = Self.menuBarHeight(of: screen)
        // The open list reaches the bar's bottom edge and cuts rows there; its first row is
        // moved down by padding inside the content instead.
        let margin = model.phase == .expanded ? 0 : IslandMetrics.topMargin
        return screen.frame.maxY - topInset - margin - height
    }

    /// A window move in progress. This is how the island lifts and drops: a layer
    /// transform cannot do it, because the panel is exactly the content's size and clips
    /// what is drawn above its top edge. `NSAnimationContext` was tried first and moved
    /// nothing, so the frame is stepped from the display link on the island's own curve.
    private struct PanelSlide {
        let fromY: CGFloat
        let toY: CGFloat
        let start: Date
        let duration: TimeInterval
    }

    private func slidePanel(toY y: CGFloat, duration: TimeInterval) {
        logger.info("slide \(Int(self.panel.frame.origin.y), privacy: .public) to \(Int(y), privacy: .public)")
        panelSlide = PanelSlide(fromY: panel.frame.origin.y, toY: y, start: .now, duration: duration)
        startAssertions()
    }

    /// One step of the lift, on the same clock and curve as the layer animation.
    private func advancePanelSlide() {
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

    private func movePanel(toY y: CGFloat) {
        guard abs(panel.frame.origin.y - y) > 0.01 else { return }
        panel.setFrameOrigin(NSPoint(x: panel.frame.origin.x, y: y))
    }

    /// The window frame and where the content sits inside it.
    var probeGeometry: (frame: NSRect, hosting: NSRect, contentWidth: CGFloat, scale: CGFloat) {
        (panel.frame, content.hostingFrame, model.contentWidth, content.presentedScale)
    }

    private var lastLoggedScale: CGFloat = 1
    private var lastLoggedOriginY: CGFloat = 0
    private var panelSlide: PanelSlide?
    /// True when the list has more rows than fit. A scroll gesture then belongs to the
    /// list, not to the dismiss gesture.
    private var listIsScrollable: Bool { model.phase == .expanded && model.listScrolls }

    /// Which row the pointer is over in the open list, from where the rows are drawn right
    /// now, so a scrolled list names the row under the pointer and not the one that would
    /// be there at the top. Nil in the gaps, above the first row and under the last.
    private func rowUnderPointer() -> Int64? {
        guard model.phase == .expanded else { return nil }
        return model.rowID(atListY: panel.frame.maxY - NSEvent.mouseLocation.y)
    }
}
