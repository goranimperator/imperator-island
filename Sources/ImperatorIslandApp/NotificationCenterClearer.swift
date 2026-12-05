import Foundation
import IslandCore
import UserNotifications
import os

/// Empties the whole notification centre. macOS has no API for that, so the route is the
/// daemon: stop it, delete the notification rows in its store, start it again, restart the
/// UI that draws the list, and then read the store back so the answer is counted and not
/// assumed. App registrations and per app settings live in the same store and are left
/// alone; clearing them reset every app's notification settings and left usernoted unable
/// to read its own store.
struct NotificationCenterClearer {
    enum Outcome: Equatable {
        case cleared(rowsLeft: Int)
        case failed(String)
    }

    private let logger = Logger(subsystem: "com.goran.ImperatorIsland", category: "notifications")

    func clear() async -> Outcome {
        // Anything this app delivered itself goes first, before the daemon is touched.
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()

        let database: NotificationDatabase
        switch NotificationDatabase.resolve() {
        case .found(let found):
            database = found
        case .permissionDenied:
            return .failed("Full Disk Access is missing")
        case .missing:
            return .failed("Notification store not found")
        }

        if run("/usr/bin/killall", ["usernoted"]) != 0 {
            logger.info("clear: usernoted was not running")
        }

        do {
            // In this process: Full Disk Access belongs to the app, not to a helper it
            // would launch, so shelling out to sqlite3 is denied.
            try database.deleteAllRecords()
        } catch {
            // The daemon is already down. Bring it back before reporting, or the Mac is
            // left with no notifications at all instead of a failed clear.
            _ = restartDaemon()
            logger.error("clear: deleting the store rows failed")
            return .failed("Could not delete the store rows")
        }

        guard restartDaemon() else {
            logger.error("clear: restarting usernoted failed")
            return .failed("Could not restart the notification daemon")
        }

        try? await Task.sleep(for: .seconds(2))

        guard case .found(let after) = NotificationDatabase.resolve() else {
            logger.error("clear: the store could not be read back")
            return .failed("The store could not be read back")
        }
        do {
            let rowsLeft = try after.recordCount()
            if rowsLeft == 0 {
                logger.info("clear: store empty")
            } else {
                logger.notice("clear: \(rowsLeft) rows left")
            }
            return .cleared(rowsLeft: rowsLeft)
        } catch {
            logger.error("clear: counting the store failed")
            return .failed("The store could not be read back")
        }
    }

    /// False when the daemon could not be started, which the caller must report instead
    /// of leaving the Mac without notifications.
    private func restartDaemon() -> Bool {
        let kickstart = run("/bin/launchctl", ["kickstart", "-k", "gui/\(getuid())/com.apple.usernoted"])
        _ = run("/usr/bin/killall", ["NotificationCenter"])
        if kickstart == 0 { return true }
        // kickstart can report a failure while the daemon is already back up. Ask the
        // system whether it is running before telling the user the clear failed.
        logger.notice("clear: kickstart reported \(kickstart, privacy: .public), checking the daemon")
        for _ in 0..<10 {
            if run("/usr/bin/pgrep", ["-x", "usernoted"]) == 0 { return true }
            Thread.sleep(forTimeInterval: 0.2)
        }
        return false
    }

    private func run(_ path: String, _ arguments: [String]) -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return -1
        }
        process.waitUntilExit()
        return process.terminationStatus
    }
}
