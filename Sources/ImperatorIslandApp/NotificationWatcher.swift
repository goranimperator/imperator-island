import Foundation
import IslandCore
import os

/// Reads the notification store on a short timer and hands out whatever is new.
///
/// Polling is the only route: macOS exposes no observer for other apps'
/// notifications, and the store is written by the system daemon a few seconds after
/// the banner is drawn. Two facts follow and both are visible to the user:
/// a notification can arrive at the island a few seconds after its banner, and one
/// the sender withdraws within that window never reaches the island at all.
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
    private let logger = Logger(subsystem: "com.goran.ImperatorIsland", category: "notifications")
    private let pollInterval: Duration = .milliseconds(500)
    /// Guards the one field two threads touch. Everything else on this object is
    /// read and written by the polling task alone.
    private let lock = NSLock()
    private var reloadRequested = false
    private var task: Task<Void, Never>?
    private var database: NotificationDatabase?
    private var cursor: Int64 = -1
    private var readCount = 0
    private var lastSignature: String?
    private var lastState: State?
    private var loggedShapeGap = false
    /// While the store is unreachable, the reader tries again every few seconds
    /// instead of on every tick. A denial is not going to clear in half a second,
    /// and each attempt logs a failed open.
    private var retryAt: Date?

    private var onNotification: NotificationHandler?
    private var onState: StateHandler?

    func start(onNotification: @escaping NotificationHandler, onState: @escaping StateHandler) {
        self.onNotification = onNotification
        self.onState = onState
        guard task == nil else { return }
        let interval = pollInterval
        task = Task.detached(priority: .utility) { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                self.poll()
                try? await Task.sleep(for: interval)
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
    }

    /// Called when the user says they granted access, so the app does not wait for
    /// the next tick with a stale denial on screen. It only raises a flag: the store
    /// copy and the query stay on the polling task, off the main thread, and land
    /// within one interval.
    func checkNow() {
        lock.lock()
        reloadRequested = true
        lock.unlock()
    }

    private func poll() {
        lock.lock()
        let requested = reloadRequested
        reloadRequested = false
        lock.unlock()

        if requested {
            database = nil
            cursor = -1
            lastSignature = nil
            lastState = nil
            retryAt = nil
        }

        if let retryAt, Date.now < retryAt { return }

        if database == nil {
            switch NotificationDatabase.resolve() {
            case .found(let found):
                do {
                    cursor = Self.startCursor(newest: try found.maxRecordID())
                } catch {
                    retryAt = Date.now.addingTimeInterval(3)
                    publish(Self.state(for: error, at: found.databaseURL))
                    return
                }
                database = found
                retryAt = nil
                lastSignature = nil
                logHealth(found)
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

        guard let store = database else { return }
        guard let signature = Self.signature(of: store.databaseURL), signature != lastSignature else { return }
        lastSignature = signature

        do {
            let page = try store.fetchPage(after: cursor)
            let fresh = page.items
            logger.info("store read: \(page.rawRecords) rows, \(fresh.count) usable, \(page.silencedRecords) not presented")
            if let newest = page.newestRecordID, newest > cursor {
                // Move past rows that were silenced, or they would be re-read on every
                // tick and never leave the cursor behind.
                cursor = newest
                Self.saveCursor(cursor)
            }
            if page.silencedRecords > 0 {
                // Shown anyway. The flag is also set on banners that were drawn, so it
                // cannot decide what the island offers to show.
                logger.notice("\(page.silencedRecords) rows were marked not presented by macOS, shown anyway")
            }
            if page.rawRecords > fresh.count, !loggedShapeGap {
                // Key names only. This is what tells a parser that does not match
                // this macOS release from a store that really holds nothing.
                loggedShapeGap = true
                logHealth(store)
            }
            guard !fresh.isEmpty else {
                if lastState == nil { publish(.reading(readCount)) }
                return
            }
            for notification in fresh {
                readCount += 1
                let handler = onNotification
                Task { @MainActor in handler?(notification) }
            }
            publish(.reading(readCount))
        } catch {
            database = nil
            retryAt = Date.now.addingTimeInterval(3)
            publish(Self.state(for: error, at: store.databaseURL))
        }
    }

    /// Runs once per launch, and again only if a read finds rows it cannot parse.
    private func logHealth(_ store: NotificationDatabase) {
        guard let health = try? store.recordHealth() else { return }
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

    private static let cursorKey = "lastSeenRecordID"

    /// Resume from where the last run stopped, so a notification that lands while the
    /// app is being rebuilt or is closed still reaches the island. A long gap is
    /// capped: opening again after a week should not replay a week of banners.
    private static func startCursor(newest: Int64) -> Int64 {
        let stored = (UserDefaults.standard.object(forKey: cursorKey) as? NSNumber)?.int64Value
        let resume = min(stored ?? newest, newest)
        return max(0, max(resume, newest - 5))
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
