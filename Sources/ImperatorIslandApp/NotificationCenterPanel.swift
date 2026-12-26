import AppKit
import ApplicationServices
import Carbon.HIToolbox

/// Notification Center's panel, opened where nobody sees it.
///
/// Notification Center has to be open to be used through Accessibility, and it must not be
/// seen. Pressing the clock opens it. It reports its window after about 20 ms and draws it
/// after about 110, and in between the window is moved past the edge of the screens. macOS
/// puts it back the next time it opens. The work has a thread of its own because that margin
/// is short and the main thread is animating the island just then.
nonisolated final class NotificationCenterPanel {
    struct Failure: Error, Equatable {
        let reason: String
    }

    /// Accessibility, which the user gives in Privacy & Security.
    static var isAllowed: Bool { AXIsProcessTrusted() }

    /// One at a time, so that nobody closes the panel under another.
    private static let turn = NSLock()

    private let away: AXValue
    private let process: pid_t
    private let center: AXUIElement
    private let clock: AXUIElement
    /// The widgets on the desktop belong to Notification Center too, and stay where they are.
    private var desktopWindows: [AXUIElement] = []
    private var window: AXUIElement?
    /// On while a new window means that the panel is opening.
    private var isCatching = false

    /// Hands the panel to `work`, on a thread with its own run loop. `work` answers once, and
    /// may go on after that, to close the panel. `away` is a point past every screen,
    /// measured from the top left.
    static func use<Answer: Sendable>(
        away: CGPoint,
        _ work: @escaping @Sendable (NotificationCenterPanel, _ answer: (Result<Answer, Failure>) -> Void) -> Void
    ) async throws(Failure) -> Answer {
        let result: Result<Answer, Failure> = await withCheckedContinuation { continuation in
            let thread = Thread {
                turn.withLock {
                    guard let panel = NotificationCenterPanel(away: away) else {
                        continuation.resume(returning: .failure(Failure(reason: "Notification Center or the clock was not found")))
                        return
                    }
                    work(panel) { continuation.resume(returning: $0) }
                }
            }
            thread.name = "Notification Center panel"
            thread.qualityOfService = .userInteractive
            thread.threadPriority = 1
            thread.start()
        }
        return try result.get()
    }

    private init?(away: CGPoint) {
        // A busy Notification Center must not hold a click for the six seconds that are
        // the default.
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 1)
        var point = away
        guard let away = AXValueCreate(.cgPoint, &point),
              let process = Self.process("com.apple.notificationcenterui"),
              let menuBar = Self.process("com.apple.MenuBarAgent"),
              let extras: AXUIElement = AXUIElementCreateApplication(menuBar).element("AXExtrasMenuBar"),
              let clock = extras.first(depth: 4, where: { $0.identifier == "com.apple.menuextra.clock" })
        else { return nil }
        self.away = away
        self.process = process
        self.center = AXUIElementCreateApplication(process)
        self.clock = clock
    }

    // MARK: - Opening and closing

    /// For when nothing is on screen: a panel or a banner that is there already cannot be
    /// hidden. Closed again with `close`.
    func open() throws(Failure) {
        window = nil
        desktopWindows = center.windows
        guard let observer = observeNewWindows() else { throw Failure(reason: "no news from Notification Center") }
        defer { CFRunLoopRemoveSource(CFRunLoopGetCurrent(), AXObserverGetRunLoopSource(observer), .defaultMode) }

        isCatching = true
        clock.press()
        if !Self.wait(0.7, until: { window != nil }), !isOnScreen {
            // The clock can believe that the panel is open when it is not.
            clock.press()
            Self.wait(0.7) { window != nil }
        }
        isCatching = false
        if window == nil {
            // It can stand there in full view.
            close()
            throw Failure(reason: "Notification Center did not open")
        }
    }

    /// Escape, sent to Notification Center alone. Pressing the clock again would also close
    /// the panel, but the clock is a switch: when another app comes to the front, the panel
    /// closes by itself, and the clock then opens it again in full view.
    func close() {
        var tries = 0
        // A banner is no panel: Escape does nothing to it, and it goes by itself.
        while tries < 2, window != nil || (isOnScreen && isPanelThere) {
            window = nil
            tries += 1
            for isDown in [true, false] {
                CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_Escape), keyDown: isDown)?.postToPid(process)
            }
            // The next one starts with the panel gone.
            // `isOnScreen` lists every window of the system, so it is asked a few times a
            // second and not every few milliseconds.
            if Self.wait(1, every: 0.04, until: { !isOnScreen }) { return }
        }
    }

    /// The panel, whoever opened it. Only the panel has the Edit Widgets button.
    private var isPanelThere: Bool {
        center.windows.contains { $0.first(depth: 4) { $0.identifier == Self.editWidgets } != nil }
    }

    /// An alert stays on screen until it is answered, unlike a banner.
    var isAlertOnScreen: Bool {
        isOnScreen && firstOnScreen(where: \.isAlert) != nil
    }

    /// Windows above the desktop: the panel, or a banner. The widgets are below it.
    var isOnScreen: Bool {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[CFString: Any]] ?? []
        return windows.contains {
            $0[kCGWindowOwnerPID] as? pid_t == process && ($0[kCGWindowLayer] as? Int ?? 0) > 0
        }
    }

    private func observeNewWindows() -> AXObserver? {
        var observer: AXObserver?
        AXObserverCreate(process, { _, element, _, context in
            guard let context else { return }
            Unmanaged<NotificationCenterPanel>.fromOpaque(context).takeUnretainedValue().appeared(element)
        }, &observer)
        guard let observer,
              AXObserverAddNotification(
                  observer,
                  center,
                  kAXCreatedNotification as CFString,
                  Unmanaged.passUnretained(self).toOpaque()
              ) == .success
        else { return nil }
        CFRunLoopAddSource(CFRunLoopGetCurrent(), AXObserverGetRunLoopSource(observer), .defaultMode)
        return observer
    }

    /// Moves the panel out of sight. Nothing is asked of it first: every question waits for
    /// Notification Center to finish what it is doing, and by then it has drawn.
    private func appeared(_ element: AXUIElement) {
        guard isCatching, !desktopWindows.contains(where: { CFEqual($0, element) }) else { return }
        guard AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, away) == .success else { return }
        window = element
        isCatching = false
    }

    // MARK: - What is in it

    private static let editWidgets = "widget-editor-button"
    private static let clearMenu = "xmark"

    /// What the open panel lists: the notifications, the stacks, and the heading above the
    /// ones already seen with its button. Empty when it says that there are none. Nil when
    /// that cannot be told: it is on its way up or down, or it does not answer.
    var list: [AXUIElement]? {
        let parts = window?.first(depth: 3) { $0.role == kAXScrollAreaRole }?.children ?? []
        guard parts.contains(where: { $0.identifier == Self.editWidgets }) else { return nil }
        // One new notification alone has no list around it.
        let found = parts.first { $0.identifier == "AXNotificationListItems" || $0.notificationID != nil }
        let items = found.map { $0.notificationID == nil ? $0.children : [$0] } ?? []
        if !items.isEmpty { return items }
        // The Clear Notifications menu is there as long as something is listed.
        return parts.contains { $0.identifier == Self.clearMenu } ? nil : []
    }

    /// Opens the Clear Notifications menu and chooses the item with one of these names. A menu
    /// is always drawn on a screen, so it shows at the edge of it until the choice is made.
    func chooseInMenu(_ names: Set<String>) {
        guard let menu = window?.first(depth: 4, where: { $0.identifier == Self.clearMenu }) else { return }
        AXUIElementPerformAction(menu, kAXShowMenuAction as CFString)
        var item: AXUIElement?
        Self.wait(0.5) {
            item = menu.first(depth: 2) { $0.role == kAXMenuItemRole && names.contains($0.string(kAXTitleAttribute) ?? "") }
            return item != nil
        }
        item?.press()
    }

    /// The first element that fits in a panel or a banner that is on screen already.
    func firstOnScreen(where fits: (AXUIElement) -> Bool) -> AXUIElement? {
        for window in center.windows {
            if let found = window.first(depth: 12, where: fits) { return found }
        }
        return nil
    }

    // MARK: - Help

    /// Keeps the run loop going while it waits, so news of a window is never late.
    @discardableResult
    static func wait(_ seconds: Double, every interval: Double = 0.003, until isDone: () -> Bool) -> Bool {
        let end = ContinuousClock.now + .seconds(seconds)
        while !isDone() {
            if ContinuousClock.now >= end { return false }
            // Without the observer the run loop has nothing to wait for and returns at once.
            if CFRunLoopRunInMode(.defaultMode, interval, true) == .finished { Thread.sleep(forTimeInterval: interval) }
        }
        return true
    }

    private static func process(_ bundleIdentifier: String) -> pid_t? {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).first?.processIdentifier
    }
}

nonisolated extension AXUIElement {
    private func value(_ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(self, name as CFString, &value)
        return value
    }

    func string(_ name: String) -> String? { value(name) as? String }

    fileprivate func element(_ name: String) -> AXUIElement? {
        guard let value = value(name), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return unsafeDowncast(value, to: AXUIElement.self)
    }

    var identifier: String? { string(kAXIdentifierAttribute) }
    var role: String? { string(kAXRoleAttribute) }
    var children: [AXUIElement] { value(kAXChildrenAttribute) as? [AXUIElement] ?? [] }
    fileprivate var windows: [AXUIElement] { value(kAXWindowsAttribute) as? [AXUIElement] ?? [] }

    /// The id of the record in the store. Only a notification and a stack have one.
    var notificationID: UUID? { identifier.flatMap(UUID.init(uuidString:)) }

    /// From an app with the style Alerts, on screen or in the list.
    var isAlert: Bool { string(kAXSubroleAttribute)?.hasPrefix("AXNotificationCenterAlert") == true }

    /// Several notifications folded into one row.
    var isStack: Bool { string(kAXSubroleAttribute)?.hasSuffix("Stack") == true }

    @discardableResult
    func press() -> Bool {
        AXUIElementPerformAction(self, kAXPressAction as CFString) == .success
    }

    /// The first element that fits, from this one down.
    func first(depth: Int, where fits: (AXUIElement) -> Bool) -> AXUIElement? {
        if fits(self) { return self }
        guard depth > 0 else { return nil }
        for child in children {
            if let found = child.first(depth: depth - 1, where: fits) { return found }
        }
        return nil
    }
}
