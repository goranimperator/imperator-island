import IslandCore
import UserNotifications
import os

/// Clear all from the app's side. What this app delivered itself goes first, then the
/// whole notification centre through `NotificationCenterReset`, which stops the daemon,
/// deletes the rows and waits for the restart off the main thread.
enum NotificationCenterClearer {
    private static let logger = Logger(subsystem: AppIdentity.bundleIdentifier, category: "notifications")

    static func clear() async -> NotificationCenterReset.Outcome {
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
        let logger = Self.logger
        let reset = NotificationCenterReset(system: .live { message in
            logger.info("\(message, privacy: .public)")
        })
        return await reset.run()
    }
}
