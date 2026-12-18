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
    /// Menu bar wide scroll: a trackpad swipe or a few wheel notches over the bar opens
    /// the list. It is the only way in with the mouse.
    private var menuBarScrollMonitor: Any?
    private var menuBarScrollLocalMonitor: Any?
    private var scroll = ScrollGesture()
    private var needsLayout = true
    /// The red dot over the icon while notifications wait. A view on top of the button,
    /// so the glyph underneath stays a template and keeps tinting for light and dark.
    private var badgeDot: NSView?
    /// The transparent view over the button that reads clicks.
    private weak var clickOverlay: NSView?
    /// Gesture trouble is invisible otherwise: whether the overlay saw the mouse at all
    /// is the first question, and the answer is in the log.
    private let logger = Logger(subsystem: AppIdentity.bundleIdentifier, category: "status")

    init(app: AppDelegate) {
        self.app = app
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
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
        button.toolTip = "Imperator Island. Scroll down over the menu bar for notifications."
        // A click opens the menu on the way down, with either button.
        let overlay = StatusItemClickOverlay(frame: button.bounds)
        overlay.autoresizingMask = [.width, .height]
        overlay.onMouseDown = { [weak self] in
            self?.toggle()
            self?.logger.info("status click, menu open \(self?.panel.isVisible ?? false, privacy: .public)")
        }
        // The overlay takes every click, so the button's own action is only what VoiceOver and
        // the keyboard press. They have no scroll: the list is an action of its own.
        button.target = self
        button.action = #selector(pressed)
        button.setAccessibilityLabel(AppIdentity.name)
        button.setAccessibilityCustomActions([
            NSAccessibilityCustomAction(name: "Show notifications") { [weak self] in
                self?.app.showNotificationList()
                return true
            }
        ])
        button.addSubview(overlay)
        clickOverlay = overlay
        installMenuBarScroll()
        logger.info("status item frame \(String(describing: button.bounds), privacy: .public), overlay \(String(describing: overlay.frame), privacy: .public)")
        updateBadge(app.pendingCount)
    }

    /// The brandbook badge: an 8 pt red dot in the corner of the icon, only while
    /// something waits that nobody has seen. A single arrival is what the island itself
    /// shows, so the icon stays plain for it.
    private func updateBadge(_ count: Int) {
        guard let button = statusItem.button else { return }
        // The overlay is laid out before the item has a width. Without this, an item
        // that reported zero bounds at configure time would keep a zero sized overlay
        // that never receives a click.
        clickOverlay?.frame = button.bounds
        button.alphaValue = 1
        button.imagePosition = .imageOnly
        if button.image == nil { button.image = MenuBarIcon.make(size: 18) }
        button.setAccessibilityValue(count > 0 ? "\(count) waiting" : nil)

        guard count > 0 else {
            badgeDot?.removeFromSuperview()
            badgeDot = nil
            return
        }
        let dot = badgeDot ?? BadgeDotView()
        dot.frame = MenuBarIcon.badgeRect(in: button.bounds)
        if badgeDot == nil {
            dot.wantsLayer = true
            dot.layer?.backgroundColor = MenuBarIcon.badgeColor.cgColor
            dot.layer?.cornerRadius = MenuBarIcon.badgeDiameter / 2
            button.addSubview(dot)
            badgeDot = dot
        }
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
            _ = app.pendingCount
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.observeContent()
                self.layoutChanged()
                self.updateBadge(self.app.pendingCount)
            }
        }
    }

    /// A click opens the menu and the next one closes it.
    func toggle() {
        if panel.isVisible {
            close()
        } else {
            open()
        }
    }

    @objc private func pressed() { toggle() }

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

    /// Scroll down over the bar opens the list. The pointer has to be in the bar band
    /// when the gesture starts, so a scroll inside any app stays with that app.
    ///
    /// Two monitors: a global one sees scrolls that go to other apps, and a local one
    /// sees the scroll over our own icon, which belongs to this app. Both feed the same
    /// gesture, since only one of them answers each event. These stay on for as long as
    /// the app runs, because the gesture is how the list opens when nothing is on screen,
    /// so each handler leaves at once for a pointer outside the bar.
    private func installMenuBarScroll() {
        guard menuBarScrollMonitor == nil else { return }
        menuBarScrollMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.scrollWheel]) { [weak self] event in
            self?.menuBarScrolled(event)
        }
        menuBarScrollLocalMonitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel]) { [weak self] event in
            self?.menuBarScrolled(event)
            return event
        }
    }

    private func menuBarScrolled(_ event: NSEvent) {
        guard isInMenuBar(NSEvent.mouseLocation) else {
            scroll.dropTravel()
            return
        }
        // Down the page opens the list and up closes it, with the same threshold in both
        // directions, so one gesture does one thing. Inertia after the fingers lift never
        // counts: the list opens on the fingers, not on the coast that follows them.
        switch scroll.feed(event) {
        case .expand:
            // The menu is already up, so there is nothing to open.
            guard !panel.isVisible else { return }
            app.showNotificationList()
            logger.info("menu bar scroll, list opened")
        case .dismiss:
            let closed = app.closeNotificationList()
            logger.info("menu bar scroll up, list closed \(closed, privacy: .public)")
        case nil:
            break
        }
    }

    /// No menu bar is taller than this, so a pointer lower than this is not in one.
    private static let menuBarSearchBand: CGFloat = 80

    /// The bar is the strip between the top of the screen and the top of the usable area.
    /// Zero when the bar is hidden, and then there is nothing to swipe in.
    private func isInMenuBar(_ point: NSPoint) -> Bool {
        for screen in NSScreen.screens {
            let frame = screen.frame
            // This runs for every scroll event anywhere on the Mac. A point far below the
            // top of a screen cannot be in the bar, so most events leave here without
            // reading the visible frame.
            guard point.x >= frame.minX, point.x <= frame.maxX,
                  point.y >= frame.maxY - Self.menuBarSearchBand, point.y <= frame.maxY else { continue }
            let band = frame.maxY - screen.visibleFrame.maxY
            if band > 0, point.y >= frame.maxY - band { return true }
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
        // From the status button's lower edge, as in the other Imperator menu bar apps, so
        // the panel lands at the same height in all of them.
        let y = buttonFrame.minY - MenuPanelMetrics.gapBelowMenuBar - panel.frame.height
        panel.setFrameOrigin(NSPoint(x: x, y: y))
    }

    private func installMonitors() {
        removeMonitors()
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.closeIfPointerOutside()
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            self?.closeIfPointerOutside()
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
    /// click. A click on the status item is left to the click overlay, which is the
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

/// Covers the status item and takes its clicks.
private final class StatusItemClickOverlay: NSView {
    var onMouseDown: (() -> Void)?

    override func mouseDown(with event: NSEvent) { onMouseDown?() }
    override func rightMouseDown(with event: NSEvent) { onMouseDown?() }
}

/// The badge dot. It sits above the click overlay, so it must let every click through
/// or the corner of the icon it covers stops answering.
private final class BadgeDotView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
