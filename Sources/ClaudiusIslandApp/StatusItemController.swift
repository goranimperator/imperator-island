import AppKit
import Combine
import NotifyCore
import SwiftUI

@MainActor
final class StatusItemController {
    private let app: AppDelegate
    private let statusItem: NSStatusItem
    private let panel: MenuBarPanel
    private let hosting: NSHostingView<MenuPanelView>
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var cancellables: Set<AnyCancellable> = []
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
        button.attributedTitle = NSAttributedString(
            string: "",
            attributes: [.font: NSFont.systemFont(ofSize: 11, weight: .medium)]
        )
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

    /// The panel is content driven, so anything that can change a band asks for a
    /// fresh measurement. Without this the panel keeps the height it opened at.
    private func observeContent() {
        app.$statusText
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.layoutChanged() }
            .store(in: &cancellables)
        app.$events
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.layoutChanged() }
            .store(in: &cancellables)
        app.$interactive
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.layoutChanged() }
            .store(in: &cancellables)
        app.$queuedCount
            .receive(on: RunLoop.main)
            .sink { [weak self] count in self?.updateBadge(count) }
            .store(in: &cancellables)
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
        NSApp.activate(ignoringOtherApps: true)
        installMonitors()
    }

    func close() {
        removeMonitors()
        panel.orderOut(nil)
    }

    /// Every event and status line lands here. Laying a hidden panel out on each of
    /// them is wasted work: the flag is enough until the panel is actually shown.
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

    deinit {
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
    }
}
