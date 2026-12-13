import AppKit
import Foundation
import IslandCore
import Observation
import SwiftUI
import os

@Observable
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var state: NotificationWatcher.State = .starting
    /// Notifications waiting that nobody has seen, for the menu bar badge.
    var pendingCount = 0
    /// True while the menu shows the Clear all question.
    var isConfirmingClearAll = false

    let settings = AppSettings.shared

    private var model: IslandModel?
    private var island: IslandController?
    private var watcher = NotificationWatcher()
    private var statusItemController: StatusItemController?
    private var settingsWindow: NSWindow?
    private var lastIngest: (key: String, date: Date)?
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

        let model = IslandModel()
        let island = IslandController(model: model) { [weak self] in
            self?.settings.displaySeconds ?? 3
        }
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
            NotificationOpener.open(bundleIdentifier: bundleIdentifier)
            // Same rule as the activation listener, and doing it here means the row is
            // gone the moment it is clicked, not a moment later when the app is up.
            self.model?.removeAll(bundleIdentifier: bundleIdentifier)
        }
        model.onRequestClearAll = { [weak self] in
            self?.askToClearAll()
        }
        self.model = model
        self.island = island

        statusItemController = StatusItemController(app: self)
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
            // Clears the real Notification Center, without the confirmation: the flag
            // is the confirmation. The answer is logged rather than drawn in a button.
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(12))
                self.logger.info("probe clear: rows \(self.model?.rows.count ?? -1, privacy: .public)")
                self.clearAll()
                try? await Task.sleep(for: .seconds(10))
                exit(0)
            }
        }
        if arguments.contains("--probe-detail") {
            model.present(
                probeNotification(
                    title: "Bounce finished",
                    subtitle: "Bounce",
                    body: "Song: Imperator Theme. Bounce to /Users/goran/Music/imperator-theme-bounce-final.wav"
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
                try? await Task.sleep(for: .seconds(1.0))
                self.model?.toggleDetail(for: self.model?.rows.first?.id)
                try? await Task.sleep(for: .seconds(8))
                exit(0)
            }
        }
        if arguments.contains("--probe-confirm") {
            // Opens the Clear all question the way the list's button does, holds it for a
            // screenshot, then answers Cancel by quitting. Nothing is cleared.
            model.present(probeNotification(title: "Confirm probe", body: "The list asks before it clears"), appName: "Mail")
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1.5))
                self.model?.expand()
                try? await Task.sleep(for: .seconds(1.0))
                self.model?.requestClearAll()
                try? await Task.sleep(for: .seconds(1.0))
                let sheet = NSApp.windows.contains { $0.isVisible && $0.isSheet }
                self.logger.notice("probe confirm: asking \(self.isConfirmingClearAll, privacy: .public), sheet on screen \(sheet, privacy: .public)")
                print("probe confirm: asking \(self.isConfirmingClearAll) sheet \(sheet)")
                try? await Task.sleep(for: .seconds(6))
                exit(0)
            }
        }
        if arguments.contains("--probe-morph") {
            runMorphProbe()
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
    }

    /// The menu bar's double click, scroll and swipe. The list always opens: with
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
        // Some apps repost the same text twice, once for the banner and once for the
        // list. Two identical bodies in a row within a second are one notification.
        let key = "\(notification.bundleIdentifier)|\(notification.title)|\(notification.body)"
        let now = Date.now
        if let lastIngest, lastIngest.key == key, now.timeIntervalSince(lastIngest.date) < 1.5 {
            logger.info("skip \(notification.id) \(notification.bundleIdentifier, privacy: .public): same text within 1.5 s")
            return
        }
        lastIngest = (key, now)

        logger.notice("present \(notification.id) \(notification.bundleIdentifier, privacy: .public)")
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

    /// What the Clear all buttons draw while a clear runs or after one failed.
    var clearState: IslandModel.ClearState {
        model?.clearState ?? .idle
    }

    /// Both Clear all buttons land here, and neither clears anything. The question is
    /// asked in the menu, the way every Imperator app confirms a destructive action, so
    /// the island's list closes first and the menu opens with the question in it.
    func askToClearAll() {
        guard clearState != .clearing else { return }
        _ = island?.dismissOpenList()
        statusItemController?.open()
        isConfirmingClearAll = true
    }

    /// Clear all, confirmed. The queue empties at once and the notification centre
    /// follows off the main thread; the buttons then say what the store says.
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
        if let window = settingsWindow {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate()
            return
        }
        let view = SettingsView(app: self)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 520),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = AppIdentity.name
        window.contentView = NSHostingView(rootView: view)
        window.center()
        window.isReleasedWhenClosed = false
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        settingsWindow = window
    }

    func openFullDiskAccess() {
        FullDiskAccess.openPrivacySettings()
    }

    func openNotificationSettings() {
        FullDiskAccess.openNotificationSettings()
    }
}
