import AppKit
import Combine
import NotifyCore
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, ObservableObject {
    @Published var statusText = "Starting"
    @Published var statusIsError = false
    @Published var events: [StoredEvent] = []
    @Published var token: String = ""
    @Published var port: UInt16 = 47600
    @Published var interactive = true
    @Published var notificationsAllowed = true
    /// Items waiting behind the visible one. Drives the menu bar badge, which only
    /// marks a real queue and stays quiet for a single arrival.
    @Published var queuedCount = 0

    private var model: IslandModel?
    private var island: IslandController?
    private var receiver: HookReceiver?
    private var store: EventStore?
    private var dedupe = DedupeWindow()
    private var settingsWindow: NSWindow?
    private var statusItemController: StatusItemController?
    private var bindRetryTask: Task<Void, Never>?
    private var bindRetryAttempt = 0
    private let bindRetryLimit = 10

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        token = TokenStore.loadOrCreate()

        let store = EventStore(fileURL: AppPaths.eventsFile, limit: 500)
        self.store = store
        Task {
            let loaded = await store.load()
            await MainActor.run { self.events = loaded.reversed() }
        }

        let model = IslandModel()
        let island = IslandController(model: model)
        model.onChange = { [weak self, weak island] in
            island?.reactToModel()
            self?.queuedCount = self?.model?.queued.count ?? 0
        }
        model.onDecision = { [weak self] id, decision in
            guard let self else { return }
            Task { await self.receiver?.broker.resolve(id: id, decision: decision) }
        }
        model.persist = { QueueStore.save($0) }
        self.model = model
        self.island = island

        let waiting = QueueStore.load()
        if !waiting.isEmpty {
            model.restore(waiting)
        }

        statusItemController = StatusItemController(app: self)
        startReceiver()

        Task {
            let allowed = await Notifier.requestAuthorization()
            await MainActor.run { self.notificationsAllowed = allowed }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        receiver?.stop()
    }

    func startReceiver() {
        bindRetryTask?.cancel()
        bindRetryTask = nil
        bindRetryAttempt = 0
        startReceiverAttempt()
    }

    /// A busy port is usually another copy of the app that is still tearing down,
    /// so the receiver keeps trying instead of leaving the island deaf until the
    /// next manual restart. Backs off up to five seconds, ten attempts.
    private func scheduleBindRetry() {
        guard bindRetryAttempt < bindRetryLimit, bindRetryTask == nil else { return }
        bindRetryAttempt += 1
        let delay = min(5.0, pow(2.0, Double(bindRetryAttempt - 1)))
        let attempt = bindRetryAttempt
        bindRetryTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard let self, !Task.isCancelled else { return }
            self.bindRetryTask = nil
            self.statusText = "Port \(self.port) busy, retry \(attempt) of \(self.bindRetryLimit)"
            self.startReceiverAttempt()
        }
    }

    private func notePortBusy() {
        statusIsError = true
        statusText = "Port \(port) is already in use, retrying"
        scheduleBindRetry()
    }

    private func startReceiverAttempt() {
        receiver?.stop()
        let config = HookReceiver.Config(port: port, token: token, interactive: interactive)
        let receiver = HookReceiver(config: config) { line in
            #if DEBUG
            NSLog("ClaudiusIsland: %@", line)
            #endif
        }
        receiver.onStatusChange = { [weak self] status in
            Task { @MainActor in self?.apply(status) }
        }
        receiver.onPayload = { [weak self] payload, id in
            Task { @MainActor in self?.ingest(payload, pendingId: id) }
        }
        self.receiver = receiver
        do {
            try receiver.start()
        } catch HookReceiver.StartError.portInUse {
            notePortBusy()
        } catch HookReceiver.StartError.nonLoopbackHost {
            statusIsError = true
            statusText = "Refusing to bind anything but 127.0.0.1"
        } catch {
            statusIsError = true
            statusText = "Receiver failed: \(error)"
        }
    }

    private func apply(_ status: HookReceiver.Status) {
        switch status {
        case .listening(let port):
            bindRetryTask?.cancel()
            bindRetryTask = nil
            bindRetryAttempt = 0
            statusIsError = false
            statusText = "Listening on 127.0.0.1:\(port)"
        case .portBusy:
            notePortBusy()
        case .failed(let message):
            statusIsError = true
            statusText = message
        case .stopped:
            statusText = "Stopped"
        }
    }

    private func ingest(_ payload: HookPayload, pendingId: UUID) {
        let category = CategoryMap.category(for: payload)
        if category == .permissionRequest {
            let key = DedupeWindow.key(sessionId: payload.sessionId, toolName: payload.toolName)
            if dedupe.isDuplicate(key: key) { return }
        }

        let stored = CategoryMap.storedEvent(from: payload)
        events.insert(stored, at: 0)
        if events.count > 500 { events.removeLast(events.count - 500) }
        let persistence = store
        Task { await persistence?.append(stored) }

        let questions = QuestionParser.parse(toolInputJSON: payload.toolInputJSON)
        let wantsDecision = category == .permissionRequest && interactive
        // Claude's own window already shows what it just finished, so a finished task
        // only repeats itself there. Requests that need an answer still come through:
        // the hook is holding the connection open and Claude cannot proceed without
        // the decision, so hiding those would leave it waiting silently.
        let claudeIsFrontmost = Self.claudeIsFrontmost
        if !wantsDecision, claudeIsFrontmost { return }
        model?.present(stored: stored, pendingRequestId: wantsDecision ? pendingId : nil, questions: questions, toolInput: payload.toolInputJSON)

        if NSApp.isActive == false, !claudeIsFrontmost {
            Notifier.post(title: stored.title, body: String(stored.body.prefix(180)), category: category)
        }
    }

    /// Matched on the bundle identifier seen in `lsappinfo`, with the display name as
    /// a fallback for builds that rename theirs.
    private static var claudeIsFrontmost: Bool {
        guard let app = NSWorkspace.shared.frontmostApplication else { return false }
        if let id = app.bundleIdentifier?.lowercased(), id.contains("anthropic") { return true }
        return app.localizedName == "Claude"
    }

    func sendTestEvent() {
        let payload = HookPayload(
            hookEventName: "PermissionRequest",
            sessionId: "test-session",
            cwd: FileManager.default.currentDirectoryPath,
            toolName: "Bash",
            toolInputJSON: "{\"command\":\"npm run lint\",\"description\":\"Run lint\"}"
        )
        ingest(payload, pendingId: UUID())
    }

    /// Clearing denies every waiting request, so it asks first. Nothing is queued,
    /// nothing to confirm.
    func clearQueue() {
        guard let model, model.pendingCount > 0 else { return }
        let count = model.pendingCount
        let alert = NSAlert()
        alert.messageText = count == 1 ? "Clear 1 pending item?" : "Clear \(count) pending items?"
        alert.informativeText = "Waiting requests are denied so Claude can continue without them."
        alert.addButton(withTitle: "Clear")
        alert.addButton(withTitle: "Cancel")
        alert.alertStyle = .warning
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        model.clearQueue()
    }

    func sendTestComplete() {
        let payload = HookPayload(
            hookEventName: "Stop",
            sessionId: "test-session",
            cwd: FileManager.default.currentDirectoryPath,
            lastAssistantMessage: "All checks passed."
        )
        ingest(payload, pendingId: UUID())
    }

    func sendTestQuestion() {
        let input = """
        {"questions":[{"question":"Which database should the app use?","header":"Database","options":[{"label":"Postgres","description":"Server"},{"label":"SQLite","description":"Local file"}],"multiSelect":false}]}
        """
        let payload = HookPayload(
            hookEventName: "PermissionRequest",
            sessionId: "test-session",
            cwd: FileManager.default.currentDirectoryPath,
            toolName: "AskUserQuestion",
            toolInputJSON: input
        )
        ingest(payload, pendingId: UUID())
    }

    func openSettings() {
        if let window = settingsWindow {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let view = SettingsView(app: self)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 560),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Claudius Island"
        window.contentView = NSHostingView(rootView: view)
        window.center()
        window.isReleasedWhenClosed = false
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow = window
    }

    func rotateToken() {
        token = TokenStore.rotate()
        startReceiver()
    }

    var hookScript: String {
        """
        #!/bin/sh
        TOKEN=$(cat "$HOME/Library/Application Support/ClaudiusIsland/token")
        exec /usr/bin/curl -sS -m 600 -X POST "http://127.0.0.1:\(port)/event" \\
          -H "Authorization: Bearer $TOKEN" \\
          -H "Content-Type: application/json" \\
          --data-binary @-
        """
    }

    var hookJSON: String {
        let command = "/bin/sh \"$HOME/.claude/hooks/claudius-island.sh\""
        return """
        {
          "hooks": {
            "PermissionRequest": [
              { "hooks": [ { "type": "command", "command": "\(command)", "timeout": 600 } ] }
            ],
            "Notification": [
              { "hooks": [ { "type": "command", "command": "\(command)", "timeout": 600 } ] }
            ],
            "Stop": [
              { "hooks": [ { "type": "command", "command": "\(command)", "timeout": 30 } ] }
            ],
            "StopFailure": [
              { "hooks": [ { "type": "command", "command": "\(command)", "timeout": 30 } ] }
            ]
          }
        }
        """
    }

    func writeHookScript() {
        let directory = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".claude/hooks", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("claudius-island.sh")
        try? Data(hookScript.utf8).write(to: url, options: [.atomic])
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    }
}
