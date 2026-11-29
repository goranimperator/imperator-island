import AppKit
import IslandCore
import Observation
import SwiftUI

@MainActor
final class StatusItemController {
    private let app: AppDelegate
    private let statusItem: NSStatusItem
    private let panel: MenuBarPanel
    private let hosting: NSHostingView<MenuPanelView>
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var needsLayout = true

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
        button.target = self
        button.action = #selector(statusItemClicked)
        button.sendAction(on: [.leftMouseUp])
        button.toolTip = "Imperator Island"
        updateBadge(app.queuedCount)
    }

    /// A red dot in the icon corner only while something waits behind the item on
    /// screen, drawn into the bitmap so it keeps its colour in any menu bar. A single
    /// arrival is what the island itself shows, so the icon stays plain for it.
    private func updateBadge(_ count: Int) {
        guard let button = statusItem.button else { return }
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

    @objc private func statusItemClicked() {
        toggle()
    }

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
