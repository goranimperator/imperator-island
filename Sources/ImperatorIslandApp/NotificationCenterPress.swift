import AppKit
import ApplicationServices
import Carbon.HIToolbox
import IslandCore
import os

/// A click that lands in the right conversation, in any app.
///
/// macOS hands a click to the sending app together with data that only that app can read,
/// and only Notification Center may ask for it. So the click goes there: the same
/// notification is pressed in Notification Center, through Accessibility, and macOS does
/// the rest, also when the app is closed.
///
/// Notification Center has to be open to be pressed, and it must not be seen. Pressing the
/// clock opens it. It reports its window after about 20 ms and draws it after about 110,
/// and in between the window is moved past the edge of the screens. macOS puts it back the
/// next time it opens. The run has a thread of its own because that margin is short and
/// the main thread is animating the island just then.
nonisolated enum NotificationCenterPress {
    enum Outcome: Equatable, Sendable {
        case pressed
        /// Cleared, or sorted under a name this app does not know.
        case missing
        case unavailable(String)
    }

    /// Accessibility, which the user gives in Privacy & Security.
    static var isAllowed: Bool { AXIsProcessTrusted() }

    /// One run at a time, so that no run closes the panel under another.
    private static let turn = NSLock()

    /// `away` is a point past every screen, measured from the top left.
    static func press(_ id: UUID, appName: String, away: CGPoint) async -> Outcome {
        await withCheckedContinuation { continuation in
            let thread = Thread {
                turn.withLock {
                    guard let run = Run(id: id, appName: appName, away: away) else {
                        continuation.resume(returning: .unavailable("Notification Center or the clock was not found"))
                        return
                    }
                    run.start { continuation.resume(returning: $0) }
                }
            }
            thread.name = "Notification Center press"
            thread.qualityOfService = .userInteractive
            thread.threadPriority = 1
            thread.start()
        }
    }
}

/// One press, from the opening to the closing, on one thread with its own run loop.
private nonisolated final class Run {
    private let id: UUID
    private let appName: String
    private let away: AXValue
    private let process: pid_t
    private let center: AXUIElement
    private let clock: AXUIElement
    /// The widgets on the desktop belong to Notification Center too, and stay where they are.
    private var desktopWindows: [AXUIElement] = []
    private var panel: AXUIElement?
    /// On while a new window means that the panel is opening.
    private var isCatching = false

    init?(id: UUID, appName: String, away: CGPoint) {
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
        self.id = id
        self.appName = appName
        self.away = away
        self.process = process
        self.center = AXUIElementCreateApplication(process)
        self.clock = clock
    }

    func start(report: (NotificationCenterPress.Outcome) -> Void) {
        // Open already, or drawing a banner: nothing to open, and nothing to hide.
        if isOnScreen {
            let row = center.windows.lazy.compactMap { $0.first(depth: 12, where: self.isWanted) }.first
            report(row.map { $0.press() ? .pressed : .unavailable("the row did not take the press") } ?? .missing)
            return
        }

        desktopWindows = center.windows
        guard let observer = observeNewWindows() else {
            report(.unavailable("no news from Notification Center"))
            return
        }
        defer { CFRunLoopRemoveSource(CFRunLoopGetCurrent(), AXObserverGetRunLoopSource(observer), .defaultMode) }

        isCatching = true
        clock.press()
        if !wait(0.7, until: { panel != nil }), !isOnScreen {
            // The clock can believe that the panel is open when it is not.
            clock.press()
            wait(0.7) { panel != nil }
        }
        isCatching = false
        let outcome = panel.map(pressRow) ?? .unavailable("Notification Center did not open")
        close()
        report(outcome)
        // The next run starts with the panel gone.
        // `isOnScreen` lists every window of the system, so it is asked a few times a
        // second and not every few milliseconds.
        if !wait(1, every: 0.04, until: { !isOnScreen }) {
            close()
            wait(1, every: 0.04) { !isOnScreen }
        }
    }

    private func isWanted(_ element: AXUIElement) -> Bool {
        element.identifier?.caseInsensitiveCompare(id.uuidString) == .orderedSame && !element.isStack
    }

    // MARK: - Opening and closing

    private func observeNewWindows() -> AXObserver? {
        var observer: AXObserver?
        AXObserverCreate(process, { _, element, _, context in
            guard let context else { return }
            Unmanaged<Run>.fromOpaque(context).takeUnretainedValue().appeared(element)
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
        panel = element
        isCatching = false
    }

    /// Escape, sent to Notification Center alone. Pressing the clock again would also close
    /// the panel, but the clock is a switch: when another app comes to the front, the panel
    /// closes by itself, and the clock then opens it again in full view.
    private func close() {
        for isDown in [true, false] {
            CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_Escape), keyDown: isDown)?.postToPid(process)
        }
    }

    /// Windows above the desktop. The widgets are below it.
    private var isOnScreen: Bool {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[CFString: Any]] ?? []
        return windows.contains {
            $0[kCGWindowOwnerPID] as? pid_t == process && ($0[kCGWindowLayer] as? Int ?? 0) > 0
        }
    }

    // MARK: - Finding the row

    private func pressRow(in panel: AXUIElement) -> NotificationCenterPress.Outcome {
        let end = ContinuousClock.now + .milliseconds(1500)
        var unfolded: Set<String> = []
        var lastChange = ContinuousClock.now
        var lastRows: [NotificationCenterRows.Row] = []
        // Every look walks the panel over IPC. Quick while rows are still arriving, slower
        // once they stop changing.
        var delay = 0.004
        while ContinuousClock.now < end {
            let elements = panel.first(depth: 6, where: { $0.identifier == "AXNotificationListItems" })?.children ?? []
            let rows = elements.map { element in
                let isStack = element.isStack
                return NotificationCenterRows.Row(
                    id: element.identifier ?? "",
                    isStack: isStack,
                    label: isStack ? element.string(kAXDescriptionAttribute) ?? "" : ""
                )
            }
            if rows != lastRows {
                lastRows = rows
                lastChange = .now
                delay = 0.004
            } else {
                delay = min(delay * 1.5, 0.03)
            }
            switch NotificationCenterRows.nextStep(in: rows, toward: id, appName: appName, unfolded: unfolded) {
            case .press(let index):
                return elements[index].press() ? .pressed : .unavailable("the row did not take the press")
            case .unfold(let index):
                unfolded.insert(rows[index].id)
                elements[index].press()
            case .missing:
                // The rows arrive a moment after the window, and again after a stack unfolds.
                if ContinuousClock.now - lastChange > .milliseconds(350) { return .missing }
            }
            wait(delay) { false }
        }
        return .missing
    }

    // MARK: - Help

    /// Keeps the run loop going while it waits, so news of a window is never late.
    @discardableResult
    private func wait(_ seconds: Double, every interval: Double = 0.003, until isDone: () -> Bool) -> Bool {
        let end = ContinuousClock.now + .seconds(seconds)
        while !isDone() {
            if ContinuousClock.now >= end { return false }
            CFRunLoopRunInMode(.defaultMode, interval, true)
        }
        return true
    }

    private static func process(_ bundleIdentifier: String) -> pid_t? {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).first?.processIdentifier
    }
}

private nonisolated extension AXUIElement {
    func value(_ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(self, name as CFString, &value)
        return value
    }

    func string(_ name: String) -> String? { value(name) as? String }

    func element(_ name: String) -> AXUIElement? {
        guard let value = value(name), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return unsafeDowncast(value, to: AXUIElement.self)
    }

    var identifier: String? { string(kAXIdentifierAttribute) }
    var children: [AXUIElement] { value(kAXChildrenAttribute) as? [AXUIElement] ?? [] }
    var windows: [AXUIElement] { value(kAXWindowsAttribute) as? [AXUIElement] ?? [] }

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
