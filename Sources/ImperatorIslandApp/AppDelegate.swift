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
    /// Every bundle identifier the store has shown, so an app that the scan cannot
    /// find still gets a switch in Settings.
    var seenBundleIDs: Set<String> = []
    var queuedCount = 0

    let settings = AppSettings.shared

    private var model: IslandModel?
    private var island: IslandController?
    private var watcher = NotificationWatcher()
    private var statusItemController: StatusItemController?
    private var settingsWindow: NSWindow?
    private var lastIngest: (key: String, date: Date)?
    private var activationToken: NSObjectProtocol?
    /// Published to the reader, which checks these ids against the store after every
    /// read so a row cleared in Notification Center leaves the queue.
    private let trackedIDs = RecordIDBox()
    /// Why a notification did or did not reach the panel. The only way to tell a
    /// silent island from a missed one after the fact.
    private let logger = Logger(subsystem: "com.goran.ImperatorIsland", category: "island")

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        let model = IslandModel()
        let island = IslandController(model: model) { [weak self] in
            self?.settings.displaySeconds ?? 3
        }
        model.onChange = { [weak self, weak island] in
            island?.reactToModel()
            self?.queuedCount = self?.model?.queued.count ?? 0
            self?.trackedIDs.set(self?.model?.activeRecordIDs ?? [])
        }
        model.onQueueChange = { [weak self] in
            self?.queuedCount = self?.model?.queued.count ?? 0
            self?.trackedIDs.set(self?.model?.activeRecordIDs ?? [])
        }
        model.onOpen = { [weak self] item in
            guard let self else { return }
            let bundleIdentifier = item.notification.bundleIdentifier
            NotificationOpener.open(bundleIdentifier: bundleIdentifier)
            // Same rule as the activation listener, and doing it here means the row is
            // gone the moment it is clicked, not a moment later when the app is up.
            self.model?.removeAll(bundleIdentifier: bundleIdentifier)
        }
        model.onClearAll = { [weak self] in
            guard let self else { return }
            Task { @MainActor in
                let outcome = await NotificationCenterClearer().clear()
                switch outcome {
                case .cleared(let rowsLeft):
                    // Only an empty store is a success. Rows left over are reported,
                    // never rounded up to "done".
                    self.model?.finishClear(
                        rowsLeft == 0 ? .idle : .failed("\(rowsLeft) notifications are still in the store")
                    )
                case .failed(let reason):
                    self.model?.finishClear(.failed(reason))
                }
                // The store was emptied or replaced underneath the reader, so the
                // cursor has to follow it down or Clear all becomes a silence.
                self.watcher.resyncCursor()
            }
        }
        self.model = model
        self.island = island

        statusItemController = StatusItemController(app: self)
        observeAppActivations()
        startWatcher()
        if CommandLine.arguments.contains("--probe-overlap") {
            openSettings()
            let newest: Int64
            if case .found(let store) = NotificationDatabase.resolve(), let id = try? store.maxRecordID() {
                newest = id
            } else {
                newest = -1
            }
            let probe = IslandNotification(
                id: newest,
                bundleIdentifier: "com.apple.mail",
                title: "Overlap probe",
                subtitle: "",
                body: "Settings window is open behind this pill",
                deliveredAt: .now
            )
            model.present(probe, appName: "Mail")
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(14))
                exit(0)
            }
        }
        if CommandLine.arguments.contains("--probe-list") {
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
        if CommandLine.arguments.contains("--probe-clear") {
            // The button's own path, without the click: queue empties, the store is
            // cleared, and the answer is logged rather than drawn in a button.
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(12))
                self.logger.info("probe clear: rows \(self.model?.rows.count ?? -1, privacy: .public)")
                self.clearAll()
                try? await Task.sleep(for: .seconds(10))
                exit(0)
            }
        }
        if CommandLine.arguments.contains("--probe-detail") {
            let newest: Int64
            if case .found(let store) = NotificationDatabase.resolve(), let id = try? store.maxRecordID() {
                newest = id
            } else {
                newest = -1
            }
            let probe = IslandNotification(
                id: newest,
                bundleIdentifier: "com.apple.mail",
                title: "Bounce finished",
                subtitle: "Bounce",
                body: "Song: Imperator Theme. Bounce to /Users/goran/Music/imperator-theme-bounce-final.wav",
                deliveredAt: .now
            )
            let second = IslandNotification(
                id: newest > 0 ? newest - 1 : newest,
                bundleIdentifier: "com.apple.Safari",
                title: "Build finished",
                subtitle: "",
                body: "Twelve tests passed",
                deliveredAt: .now
            )
            model.present(probe, appName: "Mail")
            model.present(second, appName: "Safari")
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1.2))
                self.model?.expand()
                try? await Task.sleep(for: .seconds(1.0))
                self.model?.toggleDetail(for: self.model?.rows.first?.id)
                try? await Task.sleep(for: .seconds(8))
                exit(0)
            }
        }
        if CommandLine.arguments.contains("--probe-morph") {
            runMorphProbe()
        }
        if CommandLine.arguments.contains("--probe-store") {
            let rows: String
            switch NotificationDatabase.resolve() {
            case .found(let store):
                let schema = ((try? store.schemaSummary()) ?? []).map { "\($0.table)=\($0.rows)" }.joined(separator: " ")
                rows = "\(store.databaseURL.path) count \((try? store.recordCount()) ?? -1) newest \((try? store.maxRecordID()) ?? -1) tables [\(schema)]"
            case .permissionDenied(let path):
                rows = "permission denied at \(path)"
            case .missing:
                rows = "missing"
            }
            logger.info("probe store: \(rows, privacy: .public)")
            exit(0)
        }
    }

    /// Drives the morph without a mouse and prints the window size every 20 ms, so the
    /// union frame and the 0.30 s snap can be read from a terminal. Same path as a
    /// double click: `expand` and `collapse` are what the click calls.
    private func runMorphProbe() {
        // A real record id: a made up one is not in the store, and the reader drops
        // the row within a read, so the probe would measure a pill that never opened.
        let newest: Int64
        if case .found(let store) = NotificationDatabase.resolve(), let id = try? store.maxRecordID() {
            newest = id
        } else {
            newest = -1
        }
        let first = IslandNotification(
            id: newest,
            bundleIdentifier: "com.apple.mail",
            title: "Morph probe",
            subtitle: "",
            body: "First row",
            deliveredAt: .now
        )
        model?.present(first, appName: "Mail")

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

    /// The status item's double click. False when the queue is empty and there is no
    /// list to show.
    @discardableResult
    func showNotificationList() -> Bool {
        let shown = model?.showList() == true
        logger.info("list requested: shown \(shown, privacy: .public), queued \(self.model?.queued.count ?? -1, privacy: .public)")
        return shown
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
        guard settings.isEnabled(notification.bundleIdentifier) else {
            logger.info("skip \(notification.id) \(notification.bundleIdentifier, privacy: .public): switched off in settings")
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

        seenBundleIDs.insert(notification.bundleIdentifier)
        logger.notice("present \(notification.id) \(notification.bundleIdentifier, privacy: .public)")
        model?.present(notification, appName: AppIcons.name(for: notification.bundleIdentifier))
    }

    func testNotification() {
        // A fresh negative id each time. The island caches its measurements per id,
        // and a reused one would draw the second test at the first test's width.
        let sample = IslandNotification(
            id: Int64(Date.now.timeIntervalSince1970 * -1000),
            // An app that exists on every Mac, so the test shows a real icon and a
            // real name rather than the generic document slot.
            bundleIdentifier: "com.apple.mail",
            title: "Bounce finished",
            subtitle: "",
            body: "Song: Imperator Theme. Bounce to /Users/Shared/Bounces took 42 seconds.",
            deliveredAt: .now
        )
        model?.present(sample, appName: AppIcons.name(for: sample.bundleIdentifier))
    }

    /// Everything on screen goes away. The queue goes with it, so a burst does not
    /// keep the island busy after the user asked for silence.
    /// The menu's Clear all. Same single entry point as the list's button.
    func clearAll() {
        model?.requestClearAll()
    }

    func openSettings() {
        if let window = settingsWindow {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate()
            return
        }
        let view = SettingsView(app: self)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 620),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Imperator Island"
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
