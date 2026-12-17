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

    private var model: IslandModel?
    private var island: IslandController?
    private var watcher = NotificationWatcher()
    private var statusItemController: StatusItemController?
    private var settingsWindow: NSWindow?
    private var repeats = RepeatFilter()
    private var presence: ScreenPresence?
    private var activationToken: NSObjectProtocol?
    private var lastSyntheticID: Int64 = 0
    /// Published to the reader, which checks these ids against the store after every
    /// read so a row cleared in Notification Center leaves the queue.
    private let trackedIDs = RecordIDBox()
    /// Why a notification did or did not reach the panel. The only way to tell a
    /// silent island from a missed one after the fact.
    private let logger = Logger(subsystem: AppIdentity.bundleIdentifier, category: "island")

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
            self?.model?.setPaused(!visible)
        }
        AccessibilityAccess.shared.start()
        observeAppActivations()
        startWatcher()
        UpdateChecker.shared.start()
        runProbes(model: model)
    }

    private func queueChanged() {
        pendingCount = model?.pendingCount ?? 0
        trackedIDs.set(model?.activeRecordIDs ?? [])
    }

    // MARK: - Probes

    /// Developer runs that drive the island without a mouse and exit. Each one names its
    /// flag; none of them runs in a normal launch.
    private func runProbes(model: IslandModel) {
        let arguments = CommandLine.arguments
        if arguments.contains("--probe-overlap") {
            openSettings()
            model.present(
                probeNotification(title: "Overlap probe", body: "Settings window is open behind this pill"),
                appName: "Mail"
            )
            exitAfter(seconds: 14)
        }
        if arguments.contains("--probe-list") {
            // Lets the reader ingest whatever is really in the store, then opens the list
            // without a click, so the capsules and the height limit can be photographed.
            Task { @MainActor in
                // The queue shows one pill at a time, so the list must be opened while an
                // item is up: expand on the first tick that finds one.
                for _ in 0..<150 {
                    if self.model?.phase == .collapsed, self.model?.item != nil {
                        self.logger.info("probe list: rows \(self.model?.rows.count ?? -1, privacy: .public)")
                        self.model?.expand()
                        break
                    }
                    try? await Task.sleep(for: .milliseconds(200))
                }
                try? await Task.sleep(for: .seconds(14))
                exit(0)
            }
        }
        if arguments.contains("--probe-clear") {
            // Clears the real Notification Center. Nothing asks first, here or in the app;
            // the flag is the decision. The answer is logged rather than drawn in a button.
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(12))
                self.logger.info("probe clear: rows \(self.model?.rows.count ?? -1, privacy: .public)")
                self.clearAll()
                try? await Task.sleep(for: .seconds(10))
                exit(0)
            }
        }
        if arguments.contains("--probe-rows") {
            model.present(
                probeNotification(
                    title: "Bounce finished",
                    subtitle: "Bounce",
                    body: "Song: Imperator Theme. Bounce to ~/Music/imperator-theme-bounce-final.wav"
                ),
                appName: "Mail"
            )
            model.present(
                probeNotification(bundleIdentifier: "com.apple.Safari", title: "Build finished", body: "Twelve tests passed"),
                appName: "Safari"
            )
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1.2))
                self.model?.expand()
                try? await Task.sleep(for: .seconds(8))
                exit(0)
            }
        }
        if arguments.contains("--samples") {
            // Twenty made-up notifications with real app icons, in memory only: nothing is
            // written to the store. They sit beside whatever the reader finds, and Clear all
            // removes them from the list as it does the real ones, and clears the real store.
            for item in GalleryWindow.items(id: { _ in syntheticID() }).reversed() {
                model.present(item.notification, appName: item.appName)
            }
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1))
                self.model?.expand()
            }
        }
        if arguments.contains("--gallery") {
            GalleryWindow.show()
        }
        if arguments.contains("--settings") {
            openSettings()
        }
        if arguments.contains("--probe-morph") {
            runMorphProbe()
        }
        if let flag = arguments.firstIndex(of: "--probe-press"), arguments.count > flag + 3 {
            // Presses one real notification: sender, the sender's name, and the id of the row.
            // It takes the same way as a click, so the test app's notifications can be used.
            NotificationOpener.open(
                IslandNotification(
                    id: syntheticID(), bundleIdentifier: arguments[flag + 1], title: "Probe", subtitle: "", body: "",
                    deliveredAt: .now, centerID: UUID(uuidString: arguments[flag + 3])
                ),
                appName: arguments[flag + 2]
            )
            exitAfter(seconds: 4)
        }
        if arguments.contains("--probe-store") {
            let rows: String
            switch NotificationDatabase.resolve() {
            case .found(let store):
                rows = (try? store.withSnapshot { snapshot in
                    let schema = try snapshot.schemaSummary().map { "\($0.table)=\($0.rows)" }.joined(separator: " ")
                    return "\(store.databaseURL.path) count \(try snapshot.recordCount()) newest \(try snapshot.maxRecordID()) tables [\(schema)]"
                }) ?? "\(store.databaseURL.path) unreadable"
            case .permissionDenied(let path):
                rows = "permission denied at \(path)"
            case .missing:
                rows = "missing"
            }
            logger.info("probe store: \(rows, privacy: .public)")
            exit(0)
        }
    }

    /// A notification the app makes up, with a fresh negative id. No store row carries
    /// a negative id, so the reader never checks it against the store and never removes
    /// it, and a fresh one per call keeps the island's per id measurements apart.
    private func probeNotification(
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

    private func syntheticID() -> Int64 {
        let fromClock = Int64(Date.now.timeIntervalSince1970 * -1000)
        lastSyntheticID = min(fromClock, lastSyntheticID - 1)
        return lastSyntheticID
    }

    private func exitAfter(seconds: Double) {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(seconds))
            exit(0)
        }
    }

    /// Drives the morph without a mouse and prints the window size every 20 ms, so the
    /// union frame and the 0.30 s snap can be read from a terminal. Same path as a
    /// double click: `expand` and `collapse` are what the click calls.
    private func runMorphProbe() {
        model?.present(probeNotification(title: "Morph probe", body: "First row"), appName: "Mail")

        Task { @MainActor in
            let start = Date.now
            let log: @MainActor (String) -> Void = { label in
                let t = Date.now.timeIntervalSince(start)
                let geo = self.island?.probeGeometry
                let frame = geo?.frame ?? .zero
                let hosting = geo?.hosting ?? .zero
                let islandLeft = frame.minX + (frame.width - (geo?.contentWidth ?? 0)) / 2
                print(
                    String(
                        format: "%@ t=%.3f win x=%.1f w=%.0f top=%.0f hosting x=%.1f w=%.0f content=%.0f island left=%.1f right=%.1f mid=%.1f",
                        label, t, frame.minX, frame.width, frame.maxY, hosting.minX, hosting.width, geo?.contentWidth ?? 0,
                        islandLeft, islandLeft + (geo?.contentWidth ?? 0), islandLeft + (geo?.contentWidth ?? 0) / 2
                    )
                )
            }
            // Long holds: a screenshot takes about a tenth of a second, so the pill and
            // the list each stay up long enough to be caught mid movement.
            try? await Task.sleep(for: .milliseconds(2500))
            log("before expand")
            self.model?.expand()
            for _ in 0..<125 {
                try? await Task.sleep(for: .milliseconds(20))
                log("expanding")
            }
            self.model?.collapse()
            for _ in 0..<75 {
                try? await Task.sleep(for: .milliseconds(20))
                log("collapsing")
            }
            exit(0)
        }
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
        logger.notice("dismiss: \(bundleIdentifier, privacy: .public) came to the front")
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
        // The sender is already in front of the user, so the notification has been
        // seen. Showing it would put the island in the way of the app that just took
        // the screen.
        let frontmostBundle = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "nil"
        logger.info("ingest \(notification.id): sender \(notification.bundleIdentifier, privacy: .public) frontmost \(frontmostBundle, privacy: .public)")
        if BundleMatch.matches(activated: frontmostBundle, bundleIdentifier: notification.bundleIdentifier) {
            logger.info("skip \(notification.id) \(notification.bundleIdentifier, privacy: .public): app is frontmost")
            return
        }
        if repeats.isRepeat(notification) {
            logger.info("skip \(notification.id) \(notification.bundleIdentifier, privacy: .public): same text within 1.5 s")
            return
        }

        logger.notice("present \(notification.id) \(notification.bundleIdentifier, privacy: .public)")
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

    func openFullDiskAccess() {
        FullDiskAccess.openPrivacySettings()
    }

    func openNotificationSettings() {
        FullDiskAccess.openNotificationSettings()
    }
}
