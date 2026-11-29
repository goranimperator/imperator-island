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
        }
        model.onQueueChange = { [weak self] in
            self?.queuedCount = self?.model?.queued.count ?? 0
        }
        model.onOpen = { [weak self] item in
            guard let self else { return }
            NotificationOpener.open(bundleIdentifier: item.notification.bundleIdentifier)
            self.model?.dismiss()
        }
        self.model = model
        self.island = island

        statusItemController = StatusItemController(app: self)
        startWatcher()
    }

    func applicationWillTerminate(_ notification: Notification) {
        watcher.stop()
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
        watcher.start(onNotification: handler, onState: stateHandler)
    }

    func checkAccessAgain() {
        watcher.checkNow()
    }

    private func ingest(_ notification: IslandNotification) {
        if notification.bundleIdentifier == Bundle.main.bundleIdentifier { return }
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
    func clearAll() {
        model?.clearQueue()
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
