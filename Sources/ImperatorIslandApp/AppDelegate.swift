import AppKit
import Foundation
import IslandCore
import Observation
import SwiftUI
import os

@Observable
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var state: NotificationWatcher.State = .starting {
        didSet { model?.storeProblem = state.problem }
    }
    /// Notifications waiting that nobody has seen, for the menu bar badge.
    var pendingCount = 0

    let settings = AppSettings.shared

    var model: IslandModel?
    var island: IslandController?
    private var watcher = NotificationWatcher()
    private var statusItemController: StatusItemController?
    private var settingsWindow: NSWindow?
    private var repeats = RepeatFilter()
    private var presence: ScreenPresence?
    private var screenVisible = true
    let forwarder = Forwarder.shared
    private var activationToken: NSObjectProtocol?
    var lastSyntheticID: Int64 = 0
    /// Published to the reader, which checks these ids against the store after every
    /// read so a row cleared in Notification Center leaves the queue.
    private let trackedIDs = RecordIDBox()
    /// Why a notification did or did not reach the panel. The only way to tell a
    /// silent island from a missed one after the fact.
    let logger = Logger(subsystem: AppIdentity.bundleIdentifier, category: "island")

    func applicationWillFinishLaunching(_ notification: Notification) {
        // The Imperator look: dark always, the red accent instead of the system blue,
        // and the product name in Activity Monitor and the logs.
        NSApp.appearance = NSAppearance(named: .darkAqua)
        UserDefaults.standard.set(0, forKey: "AppleAccentColor")
        ProcessInfo.processInfo.setValue(AppIdentity.name, forKey: "processName")
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        MainMenu.shared.install()

        let model = IslandModel()
        let island = IslandController(
            model: model,
            displaySeconds: { [weak self] in self?.settings.displaySeconds ?? AppSettings.defaultDisplaySeconds },
            visibleRows: { [weak self] in self?.settings.visibleRows ?? IslandLayout.defaultVisibleRows }
        )
        model.onChange = { [weak self, weak island] in
            island?.reactToModel()
            self?.queueChanged()
        }
        model.onQueueChange = { [weak self] in
            self?.queueChanged()
        }
        model.onOpen = { [weak self] item in
            guard let self else { return }
            let bundleIdentifier = item.notification.bundleIdentifier
            NotificationOpener.open(item.notification, appName: item.appName)
            // Same rule as the activation listener, and doing it here means the row is
            // gone the moment it is clicked, not a moment later when the app is up.
            self.model?.removeAll(bundleIdentifier: bundleIdentifier)
        }
        model.onRequestSettings = { [weak self] in
            self?.closeNotificationList()
            self?.openSettings()
        }
        model.onRequestClearAll = { [weak self] in
            self?.clearAll()
        }
        self.model = model
        self.island = island

        statusItemController = StatusItemController(app: self)
        presence = ScreenPresence { [weak self] visible in
            self?.logger.notice("screen \(visible ? "in sight" : "out of sight", privacy: .public), \(self?.model?.pendingCount ?? 0) waiting")
            self?.screenVisible = visible
            self?.model?.setPaused(!visible)
        }
        AccessibilityAccess.shared.start()
        observeAppActivations()
        startWatcher()
        UpdateChecker.shared.start()
        #if PROBES
        runProbes(model: model)
        #endif
    }

    /// Nobody is looking at the Mac: the screen is locked or asleep, or nothing has been
    /// touched for a while.
    var isAway: Bool {
        if !screenVisible { return true }
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
        return idle >= ForwardPolicy.idleAwaySeconds
    }

    private func queueChanged() {
        pendingCount = model?.pendingCount ?? 0
        trackedIDs.set(model?.activeRecordIDs ?? [])
    }

    /// A notification the app makes up, with a fresh negative id. No store row carries
    /// a negative id, so the reader never checks it against the store and never removes
    /// it, and a fresh one per call keeps the island's per id measurements apart.
    func probeNotification(
        bundleIdentifier: String = "com.apple.mail",
        title: String,
        subtitle: String = "",
        body: String
    ) -> IslandNotification {
        IslandNotification(
            id: syntheticID(),
            bundleIdentifier: bundleIdentifier,
            title: title,
            subtitle: subtitle,
            body: body,
            deliveredAt: .now
        )
    }

    func syntheticID() -> Int64 {
        let fromClock = Int64(Date.now.timeIntervalSince1970 * -1000)
        lastSyntheticID = min(fromClock, lastSyntheticID - 1)
        return lastSyntheticID
    }

    // MARK: - Lifecycle

    func applicationWillTerminate(_ notification: Notification) {
        watcher.stop()
        if let activationToken {
            NSWorkspace.shared.notificationCenter.removeObserver(activationToken)
        }
    }

    /// The queue clears itself as you work: the moment an app comes to the front, its
    /// entries are gone. This is what makes opening the sender, by any route, count as
    /// having read it.
    private func observeAppActivations() {
        guard activationToken == nil else { return }
        activationToken = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let application = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  let bundleIdentifier = application.bundleIdentifier else {
                return
            }
            Task { @MainActor in
                self?.handleActivation(of: bundleIdentifier)
            }
        }
    }

    private func handleActivation(of bundleIdentifier: String) {
        // Our own activation is not a sender. It happens whenever the settings window
        // opens, and it must never clear anything.
        guard bundleIdentifier != Bundle.main.bundleIdentifier else { return }
        guard model?.removeAll(bundleIdentifier: bundleIdentifier) == true else { return }
        logger.notice("dismiss: \(bundleIdentifier, privacy: .private) came to the front")
    }

    func startWatcher() {
        watcher.stop()
        watcher = NotificationWatcher()
        let handler: NotificationWatcher.NotificationHandler = { [weak self] incoming in
            self?.ingest(incoming)
        }
        let stateHandler: NotificationWatcher.StateHandler = { [weak self] state in
            self?.state = state
        }
        watcher.track(recordIDs: { [box = trackedIDs] in box.current() }) { [weak self] gone in
            guard let self else { return }
            guard self.model?.removeQueued(recordIDs: gone) == true else { return }
            self.logger.notice("dismiss: \(gone.count) rows left the store")
        }
        watcher.start(onNotification: handler, onState: stateHandler)
    }

    func checkAccessAgain() {
        watcher.checkNow()
        AccessibilityAccess.shared.check()
    }

    /// The menu bar's scroll. The list always opens: with
    /// nothing to show it is the empty list, which says so.
    func showNotificationList() {
        model?.showList()
        logger.info("list requested: rows \(self.model?.rows.count ?? -1, privacy: .public)")
    }

    /// Scroll up in the menu bar. False when no list is open.
    @discardableResult
    func closeNotificationList() -> Bool {
        island?.dismissOpenList() ?? false
    }

    private func ingest(_ notification: IslandNotification) {
        if notification.bundleIdentifier == Bundle.main.bundleIdentifier { return }
        // What was sent to the phone comes back here as a Messages notification: it is
        // neither shown nor sent again.
        if forwarder.isEcho(notification) {
            logger.info("skip \(notification.id): a forwarded text coming back")
            return
        }
        forwarder.handle(notification, appName: AppIcons.name(for: notification.bundleIdentifier), isAway: isAway)
        // The sender is already in front of the user, so the notification has been
        // seen. Showing it would put the island in the way of the app that just took
        // the screen.
        let frontmostBundle = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "nil"
        logger.info("ingest \(notification.id): sender \(notification.bundleIdentifier, privacy: .private) frontmost \(frontmostBundle, privacy: .private)")
        if BundleMatch.matches(activated: frontmostBundle, bundleIdentifier: notification.bundleIdentifier) {
            logger.info("skip \(notification.id) \(notification.bundleIdentifier, privacy: .private): app is frontmost")
            return
        }
        if repeats.isRepeat(notification) {
            logger.info("skip \(notification.id) \(notification.bundleIdentifier, privacy: .private): same text within 1.5 s")
            return
        }

        logger.notice("present \(notification.id) \(notification.bundleIdentifier, privacy: .private)")
        // The name and the icon both come from Launch Services. Asking for the icon here,
        // next to the name, keeps that lookup out of the first frame of the banner.
        _ = AppIcons.image(for: notification.bundleIdentifier)
        model?.present(notification, appName: AppIcons.name(for: notification.bundleIdentifier))
    }

    func testNotification() {
        // An app that exists on every Mac, so the test shows a real icon and a real name
        // rather than the generic document slot.
        let sample = probeNotification(
            title: "Bounce finished",
            body: "Song: Imperator Theme. Bounce to /Users/Shared/Bounces took 42 seconds."
        )
        model?.present(sample, appName: AppIcons.name(for: sample.bundleIdentifier))
    }

    // MARK: - Clear all

    /// Clear all. The list button lands here, with no question first. The queue empties at once and the notification centre
    /// follows off the main thread; the button then says what the store says.
    func clearAll() {
        guard let model, model.clearAll() else { return }
        Task { @MainActor in
            let outcome = await NotificationCenterClearer.clear()
            switch outcome {
            case .cleared(let rowsLeft):
                // Only an empty store is a success. Rows left over are reported, never
                // rounded up to "done".
                model.finishClear(
                    rowsLeft == 0 ? .idle : .failed("\(rowsLeft) notifications are still in the store")
                )
            case .failed(let reason):
                model.finishClear(.failed(reason))
            }
            // The store was emptied or replaced underneath the reader, so the cursor
            // has to follow it down or Clear all becomes a silence.
            self.watcher.resyncCursor()
        }
    }

    // MARK: - Windows

    func openSettings() {
        statusItemController?.close()
        AccessibilityAccess.shared.check()
        if let window = settingsWindow {
            window.makeKeyAndOrderFront(nil)
            AppActivation.bringForward()
            return
        }
        let view = SettingsView(app: self)
        // The window takes the form's height, so no scrollbar shows.
        let hosting = NSHostingController(rootView: view)
        hosting.sizingOptions = [.preferredContentSize]
        let window = NSWindow(contentViewController: hosting)
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.title = AppIdentity.name
        // Hung from the top, not centred: the form gets its height after this, and a centred
        // window then grows past the bottom of the screen.
        if let visible = NSScreen.main?.visibleFrame {
            window.setFrameTopLeftPoint(NSPoint(x: visible.midX - SettingsView.width / 2, y: visible.maxY - 40))
        }
        window.isReleasedWhenClosed = false
        window.makeKeyAndOrderFront(nil)
        AppActivation.bringForward()
        settingsWindow = window
    }

    #if PROBES
    /// Opens the menu bar panel without a click, for the probe that measures it.
    func openMenuPanel() {
        statusItemController?.open()
    }
    #endif

    func openFullDiskAccess() {
        FullDiskAccess.openPrivacySettings()
    }

    func openNotificationSettings() {
        FullDiskAccess.openNotificationSettings()
    }
}
