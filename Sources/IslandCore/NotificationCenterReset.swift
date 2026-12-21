import Darwin
import Foundation

/// Empties the whole notification centre. macOS has no API for that, so the route is the
/// daemon: stop it, delete the notification rows in its store, start it again, restart the
/// UI that draws the list, and then read the store back so the answer is counted and not
/// assumed. App registrations and per app settings live in the same store and are left
/// alone; clearing them reset every app's notification settings and left usernoted unable
/// to read its own store.
///
/// Every step blocks: tools are waited for, SQLite waits for its lock and the daemon gets
/// time to settle. So `run` is `@concurrent` and never runs on the caller's actor, which
/// for Clear all is the main actor.
public struct NotificationCenterReset: Sendable {
    public enum Outcome: Equatable, Sendable {
        case cleared(rowsLeft: Int)
        case failed(String)
    }

    /// The parts that touch the system, passed in so a test can run the whole sequence
    /// without stopping a real daemon.
    public struct System: Sendable {
        public var locate: @Sendable () -> NotificationDatabase.Location
        /// Runs a tool to completion: its exit status and standard output.
        public var run: @Sendable (_ path: String, _ arguments: [String]) -> (status: Int32, output: String)
        public var isAlive: @Sendable (_ pid: Int32) -> Bool
        public var delete: @Sendable (NotificationDatabase) throws -> Void
        public var count: @Sendable (NotificationDatabase) throws -> Int
        public var sleep: @Sendable (Duration) async -> Void
        public var log: @Sendable (String) -> Void

        public init(
            locate: @escaping @Sendable () -> NotificationDatabase.Location,
            run: @escaping @Sendable (_ path: String, _ arguments: [String]) -> (status: Int32, output: String),
            isAlive: @escaping @Sendable (_ pid: Int32) -> Bool,
            delete: @escaping @Sendable (NotificationDatabase) throws -> Void,
            count: @escaping @Sendable (NotificationDatabase) throws -> Int,
            sleep: @escaping @Sendable (Duration) async -> Void,
            log: @escaping @Sendable (String) -> Void
        ) {
            self.locate = locate
            self.run = run
            self.isAlive = isAlive
            self.delete = delete
            self.count = count
            self.sleep = sleep
            self.log = log
        }

        /// The real Mac.
        public static func live(log: @escaping @Sendable (String) -> Void) -> System {
            System(
                locate: { NotificationDatabase.resolve() },
                run: { path, arguments in ProcessRunner.run(path, arguments) },
                isAlive: { pid in kill(pid, 0) == 0 || errno == EPERM },
                delete: { database in try database.deleteAllRecords() },
                count: { database in try database.recordCount() },
                sleep: { duration in try? await Task.sleep(for: duration) },
                log: log
            )
        }
    }

    private let system: System
    private let settleTime: Duration

    /// `settleTime` is how long the restarted daemon gets before the store is counted.
    public init(system: System, settleTime: Duration = .seconds(2)) {
        self.system = system
        self.settleTime = settleTime
    }

    @concurrent
    public func run() async -> Outcome {
        let database: NotificationDatabase
        switch system.locate() {
        case .found(let found):
            database = found
        case .permissionDenied:
            return .failed("Full Disk Access is missing")
        case .missing:
            return .failed("Notification store not found")
        }

        await stopDaemon()

        do {
            // In this process: Full Disk Access belongs to the app, not to a helper it
            // would launch, so shelling out to sqlite3 is denied.
            try system.delete(database)
        } catch {
            // The daemon is already down. Bring it back before reporting, or the Mac is
            // left with no notifications at all instead of a failed clear.
            _ = await startDaemon()
            system.log("clear: deleting the store rows failed")
            return .failed("Could not delete the store rows")
        }

        guard await startDaemon() else {
            system.log("clear: restarting usernoted failed")
            return .failed("Could not restart the notification daemon")
        }

        await system.sleep(settleTime)

        guard case .found(let after) = system.locate() else {
            system.log("clear: the store could not be read back")
            return .failed("The store could not be read back")
        }
        do {
            let rowsLeft = try system.count(after)
            system.log(rowsLeft == 0 ? "clear: store empty" : "clear: \(rowsLeft) rows left")
            return .cleared(rowsLeft: rowsLeft)
        } catch {
            system.log("clear: counting the store failed")
            return .failed("The store could not be read back")
        }
    }

    /// Stops the user's notification daemon and waits, a second at most, for the processes
    /// that were running to exit. launchd keeps usernoted alive and starts a new one at once,
    /// so "no usernoted running" may never become true; what matters is that the old
    /// process, and what it held in memory, is gone before the rows go. The wait is never a
    /// precondition: the delete is one transaction either way, and the restart that follows
    /// reloads whatever daemon is up from the cleared store.
    private func stopDaemon() async {
        let before = daemonProcesses()
        if system.run("/usr/bin/killall", ["usernoted"]).status != 0 {
            system.log("clear: usernoted was not running")
        }
        for _ in 0..<20 {
            if !before.contains(where: system.isAlive) { return }
            await system.sleep(.milliseconds(50))
        }
        system.log("clear: usernoted took more than a second to exit")
    }

    /// False when the daemon could not be started, which the caller must report instead
    /// of leaving the Mac without notifications.
    private func startDaemon() async -> Bool {
        let kickstart = system.run("/bin/launchctl", ["kickstart", "-k", "gui/\(getuid())/com.apple.usernoted"]).status
        _ = system.run("/usr/bin/killall", ["NotificationCenter"])
        if kickstart == 0 { return true }
        // kickstart can report a failure while the daemon is already back up. Ask the
        // system whether it is running before telling the user the clear failed.
        system.log("clear: kickstart reported \(kickstart), checking the daemon")
        for _ in 0..<10 {
            if !daemonProcesses().isEmpty { return true }
            await system.sleep(.milliseconds(200))
        }
        return false
    }

    /// This user's usernoted processes.
    private func daemonProcesses() -> [Int32] {
        system.run("/usr/bin/pgrep", ["-x", "-U", String(getuid()), "usernoted"]).output
            .split(whereSeparator: \.isNewline)
            .compactMap { Int32($0.trimmingCharacters(in: .whitespaces)) }
    }
}

/// Runs a tool to completion, or for `timeout` seconds. Blocks the calling thread, which
/// is why only `NotificationCenterReset.run`, off the main actor, calls it. A tool that
/// hangs is ended, so Clear all cannot wait forever for `launchctl`; its status is then
/// `ProcessRunner.timedOut`.
enum ProcessRunner {
    static let timedOut: Int32 = -2

    static func run(_ path: String, _ arguments: [String], timeout: TimeInterval = 10) -> (status: Int32, output: String) {
        let process = Process()
        process.executableURL = URL(filePath: path, directoryHint: .checkFileSystem)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return (-1, "")
        }
        let timeoutFlag = TimeoutFlag()
        let running = process
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout) {
            guard running.isRunning else { return }
            timeoutFlag.set()
            running.terminate()
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 2) {
                if running.isRunning { kill(running.processIdentifier, SIGKILL) }
            }
        }
        // Read before waiting: a tool that fills the pipe would otherwise wait for a
        // reader that is itself waiting for the tool.
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let status = timeoutFlag.isSet ? timedOut : process.terminationStatus
        return (status, String(decoding: data, as: UTF8.self))
    }
}

private final class TimeoutFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false

    var isSet: Bool { lock.withLock { value } }

    func set() { lock.withLock { value = true } }
}
