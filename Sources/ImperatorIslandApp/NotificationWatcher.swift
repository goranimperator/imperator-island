import AppKit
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
/// `StoreFileWatcher` reports a write within milliseconds. The tick behind it compares
/// the size and the modification time of the store files, and reads only when they changed,
/// so it can catch a write that was missed without copying the store when nothing was
/// written.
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

        /// What an empty list has to say instead of "No notifications".
        var problem: String? {
            switch self {
            case .reading, .starting: return nil
            case .permissionDenied, .missing: return sentence
            case .failed: return "Notifications cannot be read"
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
    /// A write reaches the store in several steps and can fire several events. One read
    /// this long after the first of them is enough.
    private let settleTime: DispatchTimeInterval = .milliseconds(120)
    /// A sender that keeps writing gets this much between two reads: each read copies the
    /// store.
    private let readSpacing: DispatchTimeInterval = .milliseconds(500)
    /// A reader that has not read successfully in this long is treated as dead, not
    /// as a quiet store. Re-arming costs nothing when nothing was wrong.
    private let staleLimit: TimeInterval = 60
    /// A re-arm while the store is genuinely unreachable would otherwise repeat every
    /// half minute for as long as the denial lasts.
    private let rearmCooldown: TimeInterval = 300

    private var files: StoreFileWatcher?
    private var pendingRead: DispatchWorkItem?
    private var lastReadAt = DispatchTime(uptimeNanoseconds: 0)
    private var ticker: DispatchSourceTimer?
    private var started = false
    private var sleepTokens: [NSObjectProtocol] = []

    private var database: NotificationDatabase?
    private var cursor: Int64 = -1
    /// Set only by `resyncCursor`, consumed by the next open of the store.
    private var ignoreStoredCursor = false
    private var readCount = 0
    /// The delivery time of the newest notification handed out, kept between runs with the
    /// cursor. A record id can be reused after the table empties, so this, and not the id,
    /// is what says a row is new.
    private var lastPresentedAt = Date.now
    /// The saved time has been read. A reopen in the same run goes on from its own.
    private var resumed = false
    private var lastSignature: StoreSignature?
    private var lastState: State?
    private var loggedShapeGap = false
    /// The parser health goes to the log once per launch, not on every reopen.
    private var loggedHealth = false
    private var retryAt: Date?
    private var lastSuccessAt = Date.now
    private var lastRearmAt = Date.distantPast
    private var vanishedGuard = VanishedGuard()
    /// The store cannot be read for want of access or because it is not there. Nothing is
    /// wrong with the reader then, so it neither rearms nor polls fast.
    private var accessProblem: Bool {
        switch lastState {
        case .permissionDenied, .missing: return true
        default: return false
        }
    }

    private var onNotification: NotificationHandler?
    private var onState: StateHandler?
    private var recordIDs: @Sendable () -> [Int64] = { [] }
    private var onVanished: @MainActor @Sendable (Set<Int64>) -> Void = { _ in }

    func start(onNotification: @escaping NotificationHandler, onState: @escaping StateHandler) {
        self.onNotification = onNotification
        self.onState = onState
        guard !started else { return }
        started = true
        queue.async { [weak self] in
            guard let self else { return }
            self.lastSuccessAt = .now
            NotificationDatabase.removeOldCopies()
            self.files = NotificationDatabase.candidateURLs.first.map { url in
                StoreFileWatcher(databaseURL: url, queue: self.queue) { [weak self] change in
                    if change == .folderReplaced { self?.reset() }
                    self?.scheduleRead()
                }
            }
            self.files?.start()
            let ticker = DispatchSource.makeTimerSource(queue: self.queue)
            ticker.setEventHandler { [weak self] in self?.tick() }
            self.ticker = ticker
            self.read(force: true)
            self.scheduleTick()
            ticker.activate()
        }
        observeSleepAndWake()
    }

    func stop() {
        started = false
        queue.async { [weak self] in
            guard let self else { return }
            self.ticker?.cancel()
            self.ticker = nil
            self.pendingRead?.cancel()
            self.pendingRead = nil
            self.files?.stop()
            self.files = nil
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
            self.rebuild()
        }
    }

    /// Starts over from the files on disk.
    private func rebuild() {
        reset()
        files?.stop()
        files?.start()
        read(force: true)
    }

    // MARK: - When to read

    /// The first write after a quiet moment is read once it has settled. Writes that follow
    /// it are part of that read, or of one read `readSpacing` later. A read is never put off
    /// because more writes arrive, or a busy store would show nothing until it went quiet.
    private func scheduleRead() {
        guard pendingRead == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            self?.pendingRead = nil
            self?.read()
        }
        pendingRead = work
        queue.asyncAfter(deadline: max(.now() + settleTime, lastReadAt + readSpacing), execute: work)
    }

    /// One shot, set again after every tick, so the pace follows what the last one found.
    /// The leeway lets the system run it together with other work instead of waking the Mac.
    private func scheduleTick() {
        let interval = WatcherPolicy.tickSeconds(
            hasStore: database != nil, seesEveryWrite: files?.seesEveryWrite == true, accessProblem: accessProblem
        )
        ticker?.schedule(deadline: .now() + .seconds(interval), leeway: .milliseconds(interval * 100))
    }

    private func tick() {
        lookForChanges()
        checkHealth()
        scheduleTick()
    }

    /// One `stat` per file, nothing more. Asking the store for its newest row id would copy
    /// the database and its write ahead log, which is the most expensive thing this app can
    /// do and does not need to happen when nothing was written. The signature is the same one
    /// the read itself checks, so a change is queued here and then confirmed there.
    private func lookForChanges() {
        if files?.seesEveryWrite != true { files?.start() }
        guard let store = database else {
            read()
            return
        }
        guard let signature = StoreSignature(of: store.databaseURL) else {
            // The files are gone: the store was replaced or removed under us.
            files?.start()
            reset()
            scheduleRead()
            return
        }
        if signature != lastSignature {
            scheduleRead()
        } else {
            // Readable and quiet. The tick just proved the store is there, which is a
            // healthy check; without this every calm minute counted as a dead reader and
            // the log filled with health noise.
            lastSuccessAt = .now
        }
    }

    /// A minute without a successful read is not a quiet Mac. The reader is rebuilt from the
    /// store on disk, and the log says so: a re-arm during normal use means something is
    /// wrong, and it must never be silent.
    private func checkHealth() {
        guard WatcherPolicy.shouldCheckHealth(accessProblem: accessProblem) else { return }
        let silence = Date.now.timeIntervalSince(lastSuccessAt)
        guard silence > staleLimit else { return }
        guard Date.now.timeIntervalSince(lastRearmAt) > rearmCooldown else { return }
        lastRearmAt = .now
        logger.error("health: \(Int(silence), privacy: .public) s without a successful read, rearming")
        rebuild()
        logger.notice("health: rearmed")
    }

    // MARK: - Reading

    private func reset() {
        database = nil
        cursor = -1
        lastSignature = nil
        lastState = nil
        retryAt = nil
        // The tick is what finds the store again, so it must not be waiting out a quiet one.
        scheduleTick()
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
        let signature = StoreSignature(of: store.databaseURL)
        if opening == nil, !force, let signature, signature == lastSignature {
            // The store is readable and quiet, which is a healthy check and not a stall.
            // Without this every quiet minute counted as a dead reader and the reader was
            // rebuilt, so a calm Mac filled the log with health noise.
            lastSuccessAt = .now
            return
        }
        lastSignature = signature
        lastReadAt = .now()

        do {
            let tracked = recordIDs()
            var health: NotificationDatabase.Health?
            let read = try store.withSnapshot { snapshot in
                if opening != nil {
                    let newest = try snapshot.maxRecordID()
                    let stored = ignoreStoredCursor ? nil : Self.storedCursor()
                    ignoreStoredCursor = false
                    let start = ResumePoint.start(
                        storedRecordID: stored,
                        storedDelivery: resumed ? lastPresentedAt : Self.storedDelivery(),
                        newest: newest
                    )
                    cursor = start.recordID
                    lastPresentedAt = start.deliveredAt
                    resumed = true
                    Self.saveCursor(cursor)
                    Self.saveDelivery(lastPresentedAt)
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
            let verdict = vanishedGuard.judge(vanished: read.vanished, trackedCount: tracked.count)
            let vanished = verdict.apply
            if verdict.recheck {
                logger.notice("store read: every tracked row looks gone, reading again to be sure")
                recheckSoon()
            }
            if !vanished.isEmpty || !fresh.isEmpty {
                let vanish = onVanished
                let deliver = onNotification
                let batch = fresh
                Task { @MainActor in
                    if !vanished.isEmpty { vanish(vanished) }
                    for notification in batch { deliver?(notification) }
                }
            }
            if PageBacklog.hasMore(rawRecords: page.rawRecords) {
                // A full page: the signature was taken before it, so the next tick would
                // call the store quiet and leave the rest of the backlog unread.
                logger.notice("store read: a full page, reading on")
                lastSignature = nil
                scheduleRead()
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
            Self.saveDelivery(lastPresentedAt)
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

    private func recheckSoon() {
        queue.asyncAfter(deadline: .now() + .seconds(1)) { [weak self] in
            self?.lastSignature = nil
            self?.scheduleRead()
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

    /// Sleep closes every descriptor: a Mac that sleeps for a day must not wake up
    /// holding file handles on a store the daemon replaced meanwhile. Wake rebuilds
    /// the reader and reads once, which is what makes a notification sent while the
    /// display was off show up on the way back.
    private func observeSleepAndWake() {
        guard sleepTokens.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter
        let sleep = center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: nil) { [weak self] _ in
            guard let self else { return }
            self.queue.async { self.files?.stop() }
        }
        let wake = center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: nil) { [weak self] _ in
            guard let self else { return }
            self.queue.async { self.rebuild() }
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

    /// Written only when it changed: a read that finds nothing new is most reads.
    private static func saveCursor(_ value: Int64) {
        guard storedCursor() != value else { return }
        UserDefaults.standard.set(NSNumber(value: value), forKey: cursorKey)
    }

    private static let deliveryKey = "lastSeenDelivery"

    private static func storedDelivery() -> Date? {
        (UserDefaults.standard.object(forKey: deliveryKey) as? NSNumber)
            .map { Date(timeIntervalSinceReferenceDate: $0.doubleValue) }
    }

    private static func saveDelivery(_ value: Date) {
        guard storedDelivery()?.timeIntervalSinceReferenceDate != value.timeIntervalSinceReferenceDate else { return }
        UserDefaults.standard.set(value.timeIntervalSinceReferenceDate, forKey: deliveryKey)
    }

    private static func state(for error: Error, at url: URL) -> State {
        switch error {
        case NotificationDatabase.AccessError.permissionDenied:
            return .permissionDenied(url.deletingLastPathComponent().fileSystemPath)
        case NotificationDatabase.AccessError.missing:
            return .missing
        case NotificationDatabase.AccessError.unreadable(let message):
            return .failed("Store unreadable: \(message)")
        default:
            return .failed(error.localizedDescription)
        }
    }
}
