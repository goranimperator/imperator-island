import AppKit
import Darwin
import Foundation
import IslandCore
import os

/// Reads the notification store and hands out whatever is new.
///
/// macOS exposes no observer for other apps' notifications, and the store is written
/// by the system daemon a few seconds after the banner is drawn. Two facts follow and
/// both are visible to the user: a notification can arrive at the island a few seconds
/// after its banner, and one the sender withdraws within that window never reaches the
/// island at all.
///
/// The store is watched on two levels and read on a third, because each of them has a
/// blind spot. A file system source catches a write within milliseconds but goes deaf
/// when the daemon replaces the file. A source on the folder catches that replacement
/// but says nothing about a write. The two second poll compares the size and the
/// modification time of the store files and reads only when they changed, so it can
/// settle both cases without copying the store when nothing was written.
nonisolated final class NotificationWatcher: @unchecked Sendable {
    enum State: Equatable, Sendable {
        case starting
        case reading(Int)
        case permissionDenied(String)
        case missing
        case failed(String)

        var isReady: Bool {
            switch self {
            case .reading: return true
            case .starting, .permissionDenied, .missing, .failed: return false
            }
        }

        var sentence: String {
            switch self {
            case .starting:
                return "Looking for the notification store"
            case .reading(let count):
                return count == 1 ? "1 notification read" : "\(count) notifications read"
            case .permissionDenied:
                return "Full Disk Access is off"
            case .missing:
                return "No notification store on this Mac"
            case .failed(let message):
                return message
            }
        }
    }

    typealias NotificationHandler = @MainActor @Sendable (IslandNotification) -> Void
    typealias StateHandler = @MainActor @Sendable (State) -> Void

    /// Unified logging is where a background app's failures are visible. Only the
    /// state goes in: notification text stays out of the log.
    private let logger = Logger(subsystem: AppIdentity.bundleIdentifier, category: "notifications")
    /// Everything that touches the store or a file descriptor runs here, in order.
    /// A read can never overlap another read, and the cursor has one owner.
    private let queue = DispatchQueue(label: AppIdentity.bundleIdentifier + ".store", qos: .utility)
    /// The fallback tick. The file sources normally arrive first; this is the one
    /// that notices a store rewritten behind a descriptor that stayed open.
    private let pollInterval: Duration = .seconds(2)
    /// A write reaches the store in several steps and can fire several events. One
    /// read after the burst is enough, and it is what keeps a busy sender from
    /// starting a read per event.
    private let debounceInterval: DispatchTimeInterval = .milliseconds(120)
    private let watchdogInterval: Duration = .seconds(30)
    /// A reader that has not read successfully in this long is treated as dead, not
    /// as a quiet store. Re-arming costs nothing when nothing was wrong.
    private let staleLimit: TimeInterval = 60
    /// A re-arm while the store is genuinely unreachable would otherwise repeat every
    /// half minute for as long as the denial lasts.
    private let rearmCooldown: TimeInterval = 300

    private var fileSource: DispatchSourceFileSystemObject?
    private var directorySource: DispatchSourceFileSystemObject?
    private var debounce: DispatchWorkItem?
    private var pollTask: Task<Void, Never>?
    private var watchdogTask: Task<Void, Never>?
    private var sleepTokens: [NSObjectProtocol] = []

    private var database: NotificationDatabase?
    private var cursor: Int64 = -1
    /// Set only by `resyncCursor`, consumed by the next open of the store.
    private var ignoreStoredCursor = false
    private var readCount = 0
    /// The delivery time of the newest notification handed out in this run. A record id
    /// can be reused after the table empties, so this, and not the id, is what says a
    /// row is new.
    private var lastPresentedAt = Date.now
    private var lastSignature: String?
    private var lastState: State?
    private var loggedShapeGap = false
    /// The parser health goes to the log once per launch, not on every reopen.
    private var loggedHealth = false
    private var retryAt: Date?
    private var lastSuccessAt = Date.now
    private var lastRearmAt = Date.distantPast

    private var onNotification: NotificationHandler?
    private var onState: StateHandler?
    private var recordIDs: @Sendable () -> [Int64] = { [] }
    private var onVanished: @MainActor @Sendable (Set<Int64>) -> Void = { _ in }

    func start(onNotification: @escaping NotificationHandler, onState: @escaping StateHandler) {
        self.onNotification = onNotification
        self.onState = onState
        guard pollTask == nil else { return }
        lastSuccessAt = .now
        queue.async { [weak self] in
            guard let self else { return }
            self.installSources()
            self.read(force: true)
        }
        observeSleepAndWake()

        let poll = pollInterval
        let watchdog = watchdogInterval
        pollTask = Task.detached(priority: .utility) { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: poll)
                guard !Task.isCancelled, let self else { return }
                self.queue.async { self.pollTick() }
            }
        }
        watchdogTask = Task.detached(priority: .utility) { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: watchdog)
                guard !Task.isCancelled, let self else { return }
                self.queue.async { self.watchdogTick() }
            }
        }
    }

    func stop() {
        pollTask?.cancel()
        pollTask = nil
        watchdogTask?.cancel()
        watchdogTask = nil
        queue.async { [weak self] in
            guard let self else { return }
            self.debounce?.cancel()
            self.debounce = nil
            self.closeSources()
        }
        for token in sleepTokens {
            NSWorkspace.shared.notificationCenter.removeObserver(token)
        }
        sleepTokens.removeAll()
    }

    /// Hands the reader the ids the island is holding. After a successful read the
    /// store is asked which of them are gone, which is how a notification cleared in
    /// Notification Center leaves the queue within one read.
    func track(
        recordIDs: @escaping @Sendable () -> [Int64],
        onVanished: @escaping @MainActor @Sendable (Set<Int64>) -> Void
    ) {
        self.recordIDs = recordIDs
        self.onVanished = onVanished
    }

    /// Called when the user says they granted access, so the app does not wait for
    /// the next tick with a stale denial on screen.
    func checkNow() {
        queue.async { [weak self] in
            guard let self else { return }
            self.reset()
            self.installSources()
            self.read(force: true)
        }
    }

    // MARK: - Sources

    /// One descriptor per level. Both are reopened whenever the store is replaced,
    /// because a descriptor keeps pointing at the file it was opened on.
    private func installSources() {
        closeSources()
        guard let url = NotificationDatabase.candidateURLs.first else { return }
        fileSource = Self.source(for: url, events: [.write, .extend, .delete, .rename, .revoke], queue: queue) { [weak self] in
            self?.scheduleRead()
        }
        directorySource = Self.source(
            for: url.deletingLastPathComponent(),
            events: [.delete, .rename, .revoke],
            queue: queue
        ) { [weak self] in
            guard let self else { return }
            // The folder changed shape, so the file under the old descriptor is gone.
            // Both levels are rebuilt before the read, never after it.
            self.reset()
            self.installSources()
            self.scheduleRead()
        }
    }

    private func closeSources() {
        fileSource?.cancel()
        directorySource?.cancel()
        fileSource = nil
        directorySource = nil
    }

    private static func source(
        for url: URL,
        events: DispatchSource.FileSystemEvent,
        queue: DispatchQueue,
        handler: @escaping @Sendable () -> Void
    ) -> DispatchSourceFileSystemObject? {
        let descriptor = open(url.path, O_EVTONLY)
        guard descriptor >= 0 else { return nil }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor,
            eventMask: events,
            queue: queue
        )
        source.setEventHandler(handler: handler)
        source.setCancelHandler { close(descriptor) }
        source.resume()
        return source
    }

    private func scheduleRead() {
        debounce?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.read()
        }
        debounce = work
        queue.asyncAfter(deadline: .now() + debounceInterval, execute: work)
    }

    // MARK: - Poll and watchdog

    /// The fallback tick is one `stat` per file, nothing more. Asking the store for its
    /// newest row id would copy the database and its write ahead log every two
    /// seconds, which is the most expensive thing this app can do and does not need to
    /// happen when nothing was written. The signature is the same one the read itself
    /// checks, so a change is queued here and then confirmed there.
    private func pollTick() {
        guard let store = database else {
            read()
            return
        }
        guard let signature = Self.signature(of: store.databaseURL) else {
            // The files are gone: the store was replaced or removed under us.
            reset()
            installSources()
            scheduleRead()
            return
        }
        if signature != lastSignature {
            scheduleRead()
        } else {
            // Readable and quiet. The poll just proved the store is there, which is a
            // healthy check; without this the watchdog counted every calm minute as a
            // dead reader and rearmed, filling the log with health noise.
            lastSuccessAt = .now
        }
    }

    /// Thirty seconds without a successful read is not a quiet Mac. After a minute the
    /// reader is rebuilt from the store on disk, and the log says so: a re-arm during
    /// normal use means something is wrong, and it must never be silent.
    private func watchdogTick() {
        let silence = Date.now.timeIntervalSince(lastSuccessAt)
        guard silence > staleLimit else { return }
        guard Date.now.timeIntervalSince(lastRearmAt) > rearmCooldown else { return }
        lastRearmAt = .now
        logger.error("health: \(Int(silence), privacy: .public) s without a successful read, rearming")
        reset()
        installSources()
        read(force: true)
        logger.notice("health: rearmed")
    }

    // MARK: - Reading

    private func reset() {
        database = nil
        cursor = -1
        lastSignature = nil
        lastState = nil
        retryAt = nil
    }

    private func read(force: Bool = false) {
        if let retryAt, Date.now < retryAt { return }

        // A store found now is opened inside the same snapshot as the read below: the
        // newest row id, the parser health and the read all come from one copy.
        var opening: NotificationDatabase?
        if database == nil {
            switch NotificationDatabase.resolve() {
            case .found(let found):
                opening = found
            case .permissionDenied(let path):
                retryAt = Date.now.addingTimeInterval(3)
                publish(.permissionDenied(path))
                return
            case .missing:
                retryAt = Date.now.addingTimeInterval(3)
                publish(.missing)
                return
            }
        }

        guard let store = database ?? opening else { return }
        let signature = Self.signature(of: store.databaseURL)
        if opening == nil, !force, let signature, signature == lastSignature {
            // The store is readable and quiet, which is a healthy check and not a stall.
            // Without this the watchdog counted every quiet minute as a dead reader and
            // rearmed, so a calm Mac filled the log with health noise.
            lastSuccessAt = .now
            return
        }
        lastSignature = signature

        do {
            let tracked = recordIDs()
            var health: NotificationDatabase.Health?
            let read = try store.withSnapshot { snapshot in
                if opening != nil {
                    let newest = try snapshot.maxRecordID()
                    let stored = ignoreStoredCursor ? nil : Self.storedCursor()
                    ignoreStoredCursor = false
                    cursor = CursorPolicy.resume(stored: stored, newest: newest)
                    Self.saveCursor(cursor)
                }
                let read = try snapshot.read(after: cursor, deliveredAfter: lastPresentedAt, tracked: tracked)
                // Key names only, once per launch and once more if a read finds rows the
                // parser cannot read: what tells a parser that does not match this macOS
                // release from a store that really holds nothing.
                let gap = read.page.rawRecords > read.page.items.count && !loggedShapeGap
                if (opening != nil && !loggedHealth) || gap {
                    health = try? snapshot.health()
                    loggedHealth = true
                    if gap { loggedShapeGap = true }
                }
                return read
            }
            if let opening {
                database = opening
                retryAt = nil
            }
            if let health { logHealth(health) }
            let page = read.page
            lastSuccessAt = .now
            // The page came back, so this is a good read. The extras are logged and
            // not retried here: the next read asks again, and the page already
            // carried the notifications the island needs.
            if read.newerFailed {
                logger.error("store read: the delivery time query failed, the page is kept")
            }
            if read.vanishedFailed {
                logger.error("store read: the vanished query failed, the page is kept")
            }
            var fresh = page.items
            logger.info("store read: cursor \(self.cursor) newest \(page.newestRecordID ?? -1), \(page.rawRecords) rows, \(fresh.count) usable, \(page.silencedRecords) not presented")

            // The cursor moves past rows that were silenced, or they would be re-read
            // on every tick and never leave the cursor behind. It is clamped to the
            // newest row, so a store that was replaced cannot leave it pointing into a
            // range that no longer exists.
            //
            // A read that finds nothing leaves the cursor alone. This is the case that
            // matters: when the notification daemon restarts it is briefly empty and
            // then writes its history back, so zeroing here replayed the whole store
            // as new notifications. The zero for an empty store belongs to the start
            // of a run, where the store is empty and stays empty.
            if let newest = page.newestRecordID {
                cursor = CursorPolicy.clamp(max(cursor, newest), newest: newest)
                Self.saveCursor(cursor)
            }

            if page.silencedRecords > 0 {
                // Shown anyway. The flag is also set on banners that were drawn, so it
                // cannot decide what the island offers to show.
                logger.notice("\(page.silencedRecords) rows were marked not presented by macOS, shown anyway")
            }
            // Runs on every read, not only when the incremental query came back empty:
            // a row above the cursor would move the cursor along and hide a reused row
            // below it for good. A record id is reused when the newest row is removed,
            // so the delivered time is the only column that always moves forward.
            if !read.newer.isEmpty {
                let already = Set(fresh.map(\.id))
                let reused = read.newer.filter { !already.contains($0.id) }
                if !reused.isEmpty {
                    logger.notice("store ids reused: \(reused.count) rows newer than the last shown row")
                    fresh.append(contentsOf: reused)
                    fresh.sort { $0.deliveredAt < $1.deliveredAt }
                }
            }

            // One hop to the main actor per read, in order: what left the store first,
            // then what arrived, oldest first.
            let vanished = read.vanished
            if !vanished.isEmpty || !fresh.isEmpty {
                let vanish = onVanished
                let deliver = onNotification
                let batch = fresh
                Task { @MainActor in
                    if !vanished.isEmpty { vanish(vanished) }
                    for notification in batch { deliver?(notification) }
                }
            }
            guard !fresh.isEmpty else {
                // Equal states are not published twice, so a quiet read is silent and the
                // first good read after a failure clears the failure.
                publish(.reading(readCount))
                return
            }
            readCount += fresh.count
            for notification in fresh {
                lastPresentedAt = max(lastPresentedAt, notification.deliveredAt)
            }
            publish(.reading(readCount))
        } catch {
            // The reader starts over, but keeps the state it last published: the same
            // failure every three seconds is one log line, not one per retry.
            let published = lastState
            reset()
            lastState = published
            retryAt = Date.now.addingTimeInterval(3)
            publish(Self.state(for: error, at: store.databaseURL))
        }
    }

    private func logHealth(_ health: NotificationDatabase.Health) {
        let shapes = health.unparsedShapes.joined(separator: " | ")
        logger.notice(
            "store check: \(health.parsedRecords) of \(health.rawRecords) newest records carry text, \(health.presentedRecords) presented\(shapes.isEmpty ? "" : ", unparsed: \(shapes)", privacy: .public)"
        )
    }

    private func publish(_ state: State) {
        guard state != lastState else { return }
        lastState = state
        logger.info("notification reader: \(state.sentence, privacy: .public)")
        let handler = onState
        Task { @MainActor in handler?(state) }
    }

    // MARK: - Sleep and wake

    /// Sleep closes both descriptors: a Mac that sleeps for a day must not wake up
    /// holding file handles on a store the daemon replaced meanwhile. Wake rebuilds
    /// the reader and reads once, which is what makes a notification sent while the
    /// display was off show up on the way back.
    private func observeSleepAndWake() {
        guard sleepTokens.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter
        let sleep = center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: nil) { [weak self] _ in
            guard let self else { return }
            self.queue.async { self.closeSources() }
        }
        let wake = center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: nil) { [weak self] _ in
            guard let self else { return }
            self.queue.async {
                self.reset()
                self.installSources()
                self.read(force: true)
            }
        }
        sleepTokens = [sleep, wake]
    }

    /// After Clear all emptied the store. A cursor left above an empty store would skip
    /// every notification that arrives afterwards, which turns Clear all into a
    /// permanent silence; this drops back to the store's own newest row, which is zero.
    func resyncCursor() {
        queue.async { [weak self] in
            guard let self else { return }
            self.database = nil
            self.cursor = -1
            self.lastSignature = nil
            // The stored cursor is the one that is too high. Treat this as a fresh run,
            // or a notification that lands during the clear is clamped away and never
            // shown.
            self.ignoreStoredCursor = true
            self.read(force: true)
        }
    }

    // MARK: - Cursor

    private static let cursorKey = "lastSeenRecordID"

    private static func storedCursor() -> Int64? {
        (UserDefaults.standard.object(forKey: cursorKey) as? NSNumber)?.int64Value
    }

    private static func saveCursor(_ value: Int64) {
        UserDefaults.standard.set(NSNumber(value: value), forKey: cursorKey)
    }

    /// Size plus modification time of the store and its write ahead log. Cheap, and
    /// it is what keeps the copy out of the loop when nothing new was written.
    private static func signature(of url: URL) -> String? {
        var parts: [String] = []
        for suffix in ["", "-wal"] {
            let path = url.path + suffix
            guard let attributes = try? FileManager.default.attributesOfItem(atPath: path),
                  let size = attributes[.size] as? NSNumber,
                  let modified = attributes[.modificationDate] as? Date else { continue }
            parts.append("\(suffix):\(size.intValue):\(modified.timeIntervalSince1970)")
        }
        return parts.isEmpty ? nil : parts.joined(separator: "|")
    }

    private static func state(for error: Error, at url: URL) -> State {
        switch error {
        case NotificationDatabase.AccessError.permissionDenied:
            return .permissionDenied(url.deletingLastPathComponent().path)
        case NotificationDatabase.AccessError.missing:
            return .missing
        case NotificationDatabase.AccessError.unreadable(let message):
            return .failed("Store unreadable: \(message)")
        default:
            return .failed(error.localizedDescription)
        }
    }
}
