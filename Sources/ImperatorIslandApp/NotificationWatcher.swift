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
    typealias NotificationHandler = @MainActor @Sendable (IslandNotification) -> Void
    typealias StateHandler = @MainActor @Sendable (StoreReader.State) -> Void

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

    private var files: StoreFileWatcher?
    private var pendingRead: DispatchWorkItem?
    private var lastReadAt = DispatchTime(uptimeNanoseconds: 0)
    private var ticker: DispatchSourceTimer?
    private var started = false
    private var sleepTokens: [NSObjectProtocol] = []

    private var reader = StoreReader(load: NotificationWatcher.savedPosition, save: NotificationWatcher.save)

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

    private func reset() {
        reader.reset()
        // The tick is what finds the store again, so it must not be waiting out a quiet one.
        scheduleTick()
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
            hasStore: reader.hasStore, seesEveryWrite: files?.seesEveryWrite == true, accessProblem: reader.accessProblem
        )
        ticker?.schedule(deadline: .now() + .seconds(interval), leeway: .milliseconds(interval * 100))
    }

    private func tick() {
        lookForChanges()
        checkHealth()
        scheduleTick()
    }

    private func lookForChanges() {
        if files?.seesEveryWrite != true { files?.start() }
        switch reader.look() {
        case .noStore:
            read()
        case .gone:
            files?.start()
            scheduleRead()
        case .changed:
            scheduleRead()
        case .quiet:
            break
        }
    }

    /// A minute without a successful read is not a quiet Mac. The reader is rebuilt from the
    /// store on disk, and the log says so: a re-arm during normal use means something is
    /// wrong, and it must never be silent.
    private func checkHealth() {
        guard let silence = reader.staleFor() else { return }
        logger.error("health: \(silence.components.seconds, privacy: .public) s without a successful read, rearming")
        rebuild()
        logger.notice("health: rearmed")
    }

    // MARK: - Reading

    private func read(force: Bool = false) {
        let began = DispatchTime.now()
        let outcome = reader.read(force: force, tracked: recordIDs)
        if outcome.copiedStore { lastReadAt = began }
        log(outcome)

        // One hop to the main actor per read, in order: what left the store first,
        // then what arrived, oldest first.
        if outcome.state != nil || !outcome.vanished.isEmpty || !outcome.fresh.isEmpty {
            Task { @MainActor [onVanished, onNotification, onState] in
                if !outcome.vanished.isEmpty { onVanished(outcome.vanished) }
                for notification in outcome.fresh { onNotification?(notification) }
                if let state = outcome.state { onState?(state) }
            }
        }

        if outcome.startsOver { scheduleTick() }
        if outcome.readOn { scheduleRead() }
        if outcome.recheck {
            queue.asyncAfter(deadline: .now() + .seconds(1)) { [weak self] in
                self?.reader.forgetSignature()
                self?.scheduleRead()
            }
        }
    }

    private func log(_ outcome: StoreReader.Outcome) {
        if let health = outcome.health {
            let shapes = health.unparsedShapes.joined(separator: " | ")
            logger.notice(
                "store check: \(health.parsedRecords) of \(health.rawRecords) newest records carry text, \(health.presentedRecords) presented\(shapes.isEmpty ? "" : ", unparsed: \(shapes)", privacy: .public)"
            )
        }
        if let read = outcome.read {
            let page = read.page
            logger.info("store read: cursor \(outcome.position) newest \(page.newestRecordID.map(String.init) ?? "none", privacy: .public), \(page.rawRecords) rows, \(page.items.count) usable, \(page.silencedRecords) not presented")
            // The page came back, so this is a good read. The extras are not retried: the next
            // read asks again.
            if read.newerFailed { logger.error("store read: the delivery time query failed, the page is kept") }
            if read.vanishedFailed { logger.error("store read: the vanished query failed, the page is kept") }
            // Shown anyway. The flag is also set on banners that were drawn, so it
            // cannot decide what the island offers to show.
            if page.silencedRecords > 0 {
                logger.notice("\(page.silencedRecords) rows were marked not presented by macOS, shown anyway")
            }
            if !read.newer.isEmpty {
                logger.notice("store ids reused: \(read.newer.count) rows newer than the last shown row")
            }
        }
        if outcome.recheck { logger.notice("store read: every tracked row looks gone, reading again to be sure") }
        if outcome.readOn { logger.notice("store read: a full page, reading on") }
        if let state = outcome.state { logger.info("notification reader: \(state.sentence, privacy: .public)") }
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

    /// After the restart that emptied the store. The daemon can write old rows back, and none
    /// of them is new. A store that Notification Center empties itself needs no word: the
    /// reader follows it down.
    func resyncCursor() {
        queue.async { [weak self] in
            guard let self else { return }
            self.reader.resync()
            self.read(force: true)
        }
    }

    // MARK: - Position

    private static let cursorKey = "lastSeenRecordID"
    private static let deliveryKey = "lastSeenDelivery"

    private static func savedPosition() -> (recordID: Int64?, deliveredAt: Date?) {
        let defaults = UserDefaults.standard
        return (
            (defaults.object(forKey: cursorKey) as? NSNumber)?.int64Value,
            (defaults.object(forKey: deliveryKey) as? NSNumber)
                .map { Date(timeIntervalSinceReferenceDate: $0.doubleValue) }
        )
    }

    /// Written only when it changed: a read that finds nothing new is most reads.
    private static func save(_ position: ResumePoint) {
        let saved = savedPosition()
        if saved.recordID != position.recordID {
            UserDefaults.standard.set(NSNumber(value: position.recordID), forKey: cursorKey)
        }
        if saved.deliveredAt != position.deliveredAt {
            UserDefaults.standard.set(position.deliveredAt.timeIntervalSinceReferenceDate, forKey: deliveryKey)
        }
    }
}
