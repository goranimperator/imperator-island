import AppKit
import IslandCore
import Observation
import SwiftUI
import os

@MainActor
final class StatusItemController {
    private let app: AppDelegate
    private let statusItem: NSStatusItem
    /// Brandbook 6.1: the standard panel, which sizes, places, shows and closes itself.
    private let panel: MenuBarPanel
    /// Menu bar wide scroll: a trackpad swipe or a few wheel notches over the bar opens
    /// the list. It is the only way in with the mouse.
    private var menuBarScrollMonitor: Any?
    private var menuBarScrollLocalMonitor: Any?
    private var scroll = ScrollGesture()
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
        self.panel = MenuBarPanel(content: MenuPanelView(app: app), width: MenuPanelView.width)
        configureStatusItem()
        observeBadge()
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

    /// Observation delivers the change on the willSet edge, before the value is
    /// readable, so the next read happens in a task on the following turn of the
    /// run loop. Re-arming first keeps the tracking alive for the next change.
    private func observeBadge() {
        withObservationTracking {
            _ = app.pendingCount
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.observeBadge()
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
        guard let button = statusItem.button else { return }
        // The panel lives as long as the app, so its switch is read again each time it
        // shows, in case System Settings changed the login item meanwhile.
        LaunchAtLogin.shared.refresh()
        panel.show(from: button)
        // As in the other Imperator apps: active and key, or AppKit draws the panel's
        // switches in their inactive grey even when on, and Escape goes to the app in front.
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKey()
    }

    func close() {
        panel.close()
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
