import AppKit
import IslandCore
import SwiftUI

final class IslandPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    var onEscape: (() -> Void)?
    var onScrollClose: (() -> Void)?
    var onScrollExpand: (() -> Void)?

    private var accumulatedScroll: CGFloat = 0
    private var lastScroll = Date.distantPast
    private var gestureConsumed = false

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            onEscape?()
        } else {
            super.keyDown(with: event)
        }
    }

    /// Two finger swipe on the island. Normalised so the sign always means the
    /// same physical direction, whatever the natural scrolling setting does to the
    /// raw deltas: swipe up dismisses, swipe down opens the preview.
    override func scrollWheel(with event: NSEvent) {
        let now = Date.now
        if event.phase == .began {
            accumulatedScroll = 0
            gestureConsumed = false
        }
        if now.timeIntervalSince(lastScroll) > 0.35 {
            accumulatedScroll = 0
            gestureConsumed = false
        }
        lastScroll = now
        // Inertia keeps arriving after the fingers lift, and one real swipe sends
        // dozens of events. The action must fire once per gesture, not per event.
        if event.momentumPhase != [] || gestureConsumed {
            super.scrollWheel(with: event)
            return
        }
        let delta = IslandSwipe.fingerDelta(event.scrollingDeltaY, inverted: event.isDirectionInvertedFromDevice)
        accumulatedScroll += delta
        if let action = IslandSwipe.action(accumulated: accumulatedScroll) {
            accumulatedScroll = 0
            gestureConsumed = true
            switch action {
            case .dismiss: onScrollClose?()
            case .expand: onScrollExpand?()
            }
        }
        super.scrollWheel(with: event)
    }
}

/// AppKit resizes a panel's content view, but `NSHostingView` keeps laying the
/// SwiftUI tree out at its own idea of the size. During the entry the pill was then
/// drawn at full width from the still narrow window's left edge, which read as the
/// island sliding in from the right. Forcing the hosted view to the container's
/// bounds on every layout clips the pill to the animated frame instead.
/// The island lives in a non activating panel, so the first click into it usually
/// only brings the window forward and never reaches SwiftUI. Answering yes here
/// delivers that first click to the hosted content, which is what makes one click
/// open the app instead of two.
final class IslandHostingView: NSHostingView<IslandView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class IslandContentView: NSView {
    private let hosting: IslandHostingView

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

    override func layout() {
        super.layout()
        hosting.frame = bounds
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class IslandController {
    private let panel: IslandPanel
    private let model: IslandModel
    private let displaySeconds: () -> Int
    private var width: Spring
    private var height: Spring
    private var displayLink: CADisplayLink?
    private var outsideMonitor: Any?
    private var closing = false
    private var closeTask: Task<Void, Never>?
    private var collapseTask: Task<Void, Never>?
    private var lastTick: CFTimeInterval = 0
    private var presentationScreen: NSScreen?
    /// What the running countdown belongs to. A countdown is only restarted when the
    /// item or the phase actually changed, so a queued arrival cannot keep the
    /// notification on screen past its chosen time.
    private var scheduledItemID: Int64?
    private var scheduledExpanded = false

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

    /// Offscreen layout is the expensive part of a size change: each probe builds a
    /// hosting view and lays the SwiftUI tree out. Both results only depend on which
    /// item is showing, the phase and the width, so they are kept until one of
    /// those changes.
    private struct MeasurementKey: Equatable {
        let itemId: Int64
        let expanded: Bool
        let width: CGFloat
    }

    private var heightCache: (key: MeasurementKey, height: CGFloat)?

    /// Text widths, not an offscreen probe: the pill is flexible now, so its fitting
    /// size under an unbounded proposal would collapse instead of reporting the ideal
    /// width. The cap lives in here too, which is what makes a long notification
    /// truncate instead of widening the capsule.
    private var measuredCollapsedWidth: CGFloat {
        guard let item = model.item else { return IslandMetrics.collapsedWidth }
        return IslandLayout.collapsedWidth(
            title: item.notification.title,
            summary: item.notification.summary
        )
    }

    private var targetWidth: CGFloat {
        switch model.phase {
        case .expanded: return IslandLayout.expandedWidth(collapsedWidth: measuredCollapsedWidth)
        default: return measuredCollapsedWidth
        }
    }

    private var targetHeight: CGFloat {
        guard let item = model.item else { return IslandMetrics.collapsedHeight }
        let expanded = model.phase == .expanded
        let key = MeasurementKey(itemId: item.id, expanded: expanded, width: targetWidth)
        if let cache = heightCache, cache.key == key { return cache.height }
        let height = measuredContentHeight(fallback: expanded ? 180 : IslandMetrics.collapsedHeight)
        heightCache = (key, height)
        return height
    }

    /// Measures the real SwiftUI content offscreen, so the panel is exactly as tall
    /// as the text and controls need and never carries empty space.
    private func measuredContentHeight(fallback: CGFloat) -> CGFloat {
        let probe = NSHostingView(rootView: IslandContent(model: model).frame(width: targetWidth))
        probe.layoutSubtreeIfNeeded()
        let height = probe.fittingSize.height
        guard height > 1 else { return fallback }
        return ceil(height)
    }

    init(model: IslandModel, displaySeconds: @escaping () -> Int) {
        self.model = model
        self.displaySeconds = displaySeconds
        self.width = Spring(value: IslandMetrics.collapsedWidth)
        self.height = Spring(value: IslandMetrics.collapsedHeight)
        self.panel = IslandPanel(
            contentRect: NSRect(x: 0, y: 0, width: IslandMetrics.collapsedWidth, height: IslandMetrics.collapsedHeight),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        configure()
    }

    private func configure() {
        panel.isFloatingPanel = true
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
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
        panel.contentView = IslandContentView(rootView: IslandView(model: model))
        panel.onEscape = { [weak self] in
            self?.model.dismiss()
        }
        panel.onScrollClose = { [weak self] in
            guard let self else { return }
            if self.model.phase == .expanded && self.previewIsScrollable { return }
            self.model.dismiss()
        }
        panel.onScrollExpand = { [weak self] in
            guard let self, self.model.phase == .collapsed else { return }
            self.model.expand()
        }
        panel.orderOut(nil)

        // A click anywhere else closes the notification, the way a banner is
        // dismissed. It never opens the app: that is the island's own click.
        outsideMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.model.item != nil else { return }
                if self.panel.frame.contains(NSEvent.mouseLocation) { return }
                self.model.dismiss()
            }
        }
    }

    func reactToModel() {
        guard model.item != nil, model.phase != .hidden else {
            cancelCollapse()
            beginClose()
            return
        }
        let wasHidden = !panel.isVisible || closing
        closing = false
        closeTask?.cancel()
        closeTask = nil
        let desiredWidth = targetWidth
        model.contentWidth = desiredWidth
        let desiredHeight = targetHeight
        let expandedNow = model.phase == .expanded
        if scheduledItemID != model.item?.id || scheduledExpanded != expandedNow {
            scheduledItemID = model.item?.id
            scheduledExpanded = expandedNow
            scheduleCollapse()
        }

        if wasHidden {
            // Present: the panel takes its final size at once and the content scales
            // up from the top centre. Resizing the window every frame forced a full
            // SwiftUI layout per tick, which missed the deadline often enough to
            // read as a stutter.
            width.value = desiredWidth
            width.target = desiredWidth
            width.velocity = 0
            height.value = desiredHeight
            height.target = desiredHeight
            height.velocity = 0
            presentationScreen = activeScreen
            model.presentScale = 0
            applyFrame()
            panel.hasShadow = true
            panel.orderFrontRegardless()
            withAnimation(IslandMotion.animation) {
                model.presentScale = 1
            }
            return
        }

        // Already on screen: a width or height change is animated by the springs,
        // which is the expansion and collapse path.
        width.target = desiredWidth
        height.target = desiredHeight
        if !panel.isVisible {
            panel.orderFrontRegardless()
        }
        panel.hasShadow = false
        // Nothing moved, so the springs are already where they were asked to go and
        // starting a display link would end on its first tick.
        if width.target == desiredWidth, height.target == desiredHeight, width.isSettled, height.isSettled {
            return
        }
        startTimer()
    }

    /// The island closes itself after the chosen number of seconds. The timer only
    /// runs while the pill is collapsed: a preview the user asked for stays until
    /// it is dismissed, and starts its countdown again if it is collapsed by hand.
    private func scheduleCollapse() {
        cancelCollapse()
        guard model.phase == .collapsed else { return }
        let seconds = min(5, max(1, displaySeconds()))
        collapseTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard let self, !Task.isCancelled else { return }
            guard self.model.phase == .collapsed else { return }
            self.model.dismiss()
        }
    }

    private func cancelCollapse() {
        collapseTask?.cancel()
        collapseTask = nil
    }

    /// Scales back into the top centre point before the panel leaves the screen,
    /// so the exit is the exact reverse of the entry.
    private func beginClose() {
        guard panel.isVisible, !closing else { return }
        closing = true
        scheduledItemID = nil
        scheduledExpanded = false
        stopTimer()
        withAnimation(IslandMotion.animation) {
            model.presentScale = 0
        }
        closeTask?.cancel()
        let settle = IslandMotion.duration + 0.06
        closeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(settle))
            guard let self, !Task.isCancelled else { return }
            self.panel.orderOut(nil)
            self.closing = false
            self.model.presentScale = 0
            self.width.value = 0
            self.width.target = 0
            self.height.value = 0
            self.height.target = 0
            // Only now, with the panel off screen, may the next item come up. The
            // short beat keeps the close and the entry from landing in the same
            // frame, which read as a flicker instead of two separate islands.
            try? await Task.sleep(for: .milliseconds(60))
            guard !Task.isCancelled else { return }
            self.model.presentNext()
        }
    }

    /// A display link instead of a timer: the ticks land on the frames the screen
    /// actually presents, so the spring is sampled once per refresh and cannot
    /// drift against the compositor. A 120 Hz timer measured 1.3 ms of jitter and
    /// 13 ms spikes, which read as stutter.
    private func startTimer() {
        guard displayLink == nil, let view = panel.contentView else { return }
        lastTick = CACurrentMediaTime()
        let link = view.displayLink(target: self, selector: #selector(displayLinkFired))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    private func stopTimer() {
        displayLink?.invalidate()
        displayLink = nil
    }

    @objc private func displayLinkFired() {
        tick()
    }

    private func tick() {
        let now = CACurrentMediaTime()
        // Real elapsed time, so a late timer tick does not slow the spring down and
        // then jump. Clamped both ways: an occasional stall must not teleport the
        // pill, and a burst of catch up ticks must not make it race.
        let dt = min(1.0 / 30.0, max(1.0 / 240.0, CGFloat(now - lastTick)))
        lastTick = now
        _ = width.step(dt: dt)
        _ = height.step(dt: dt)
        applyFrame(display: false)
        guard width.isSettled && height.isSettled else { return }
        stopTimer()
        applyFrame(display: true)
        panel.hasShadow = true
    }

    /// True when the preview text is tall enough that the island shows a scroll
    /// view for it. In that case a scroll gesture belongs to the text, not to the
    /// dismiss gesture.
    private var previewIsScrollable: Bool {
        guard let item = model.item else { return false }
        let text = item.notification.body
        guard !text.isEmpty else { return false }
        let width = max(0, model.contentWidth - 32)
        return IslandLayout.detailTextHeight(text, width: width) > IslandLayout.detailCapHeight
    }

    private func applyFrame(display: Bool = true) {
        guard let screen = currentScreen else { return }
        let frame = screen.frame
        let topInset = max(screen.safeAreaInsets.top, NSStatusBar.system.thickness)
        let size = NSSize(width: max(0, width.value), height: max(0, height.value))
        let origin = NSPoint(
            x: frame.midX - size.width / 2,
            y: frame.maxY - topInset - IslandMetrics.topMargin - size.height
        )
        panel.setFrame(NSRect(origin: origin, size: size), display: display)
        // AppKit may still clamp the requested size. Centre on the width it really
        // took, so a clamped frame can never drag the pill in from one side.
        if abs(panel.frame.width - size.width) > 0.5 {
            let actual = panel.frame
            panel.setFrameOrigin(NSPoint(x: frame.midX - actual.width / 2, y: actual.origin.y))
        }
    }
}
