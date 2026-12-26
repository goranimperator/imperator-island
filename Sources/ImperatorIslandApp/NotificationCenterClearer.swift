import ApplicationServices
import IslandCore
import UserNotifications
import os

/// Clear all from the app's side.
///
/// Notification Center clears its own list, in its own panel out of sight, and the desktop
/// stays as it is. That needs Accessibility. Without it, or when the panel does not do as told,
/// `NotificationCenterReset` empties the store instead. It has to restart Notification
/// Center, which also draws the widgets on the desktop, so they go away for a moment.
enum NotificationCenterClearer {
    enum Outcome: Equatable {
        case inPlace
        case restarted(NotificationCenterReset.Outcome)
    }

    private nonisolated static let logger = Logger(subsystem: AppIdentity.bundleIdentifier, category: "notifications")

    /// On while Clear all works, the restart included. A click must not wait for the panel
    /// meanwhile, nor open it in the middle of a restart.
    private(set) static var isRunning = false

    static func clear() async -> Outcome {
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
        return await clear(
            inPlace: { () throws(NotificationCenterPanel.Failure) in
                try await sweep(away: ScreenGeometry.pastEveryScreen)
            },
            restarting: {
                await NotificationCenterReset(system: .live { message in
                    logger.info("\(message, privacy: .public)")
                }).run()
            },
            log: { logger.notice("clear: \($0, privacy: .public)") }
        )
    }

    static func clear(
        inPlace: () async throws(NotificationCenterPanel.Failure) -> Void,
        restarting: () async -> NotificationCenterReset.Outcome,
        log: (String) -> Void
    ) async -> Outcome {
        isRunning = true
        defer { isRunning = false }
        do {
            try await inPlace()
            log("done in Notification Center, nothing restarted")
            return .inPlace
        } catch {
            log("\(error.reason), restarting Notification Center")
            return .restarted(await restarting())
        }
    }

    nonisolated static let buttonNames = names(of: "Clear All")
    nonisolated static let menuItemNames = names(of: "Clear All Notifications")

    /// What Notification Center calls one of its controls, from its own strings. In every
    /// language: the one it speaks need not be the one this app was started in.
    private nonisolated static func names(of key: String) -> Set<String> {
        guard let bundle = Bundle(path: "/System/Library/CoreServices/NotificationCenter.app") else { return [key] }
        return Set(bundle.localizations.map {
            bundle.localizedString(forKey: key, value: nil, table: nil, localizations: [Locale.Language(identifier: $0)])
        })
    }

    // MARK: - In place

    private static func sweep(away: CGPoint) async throws(NotificationCenterPanel.Failure) {
        guard NotificationCenterPanel.isAllowed else { throw .init(reason: "Accessibility is off") }
        try await NotificationCenterPanel.use(away: away) { panel, answer in
            answer(Result { () throws(NotificationCenterPanel.Failure) in try sweep(panel) })
        }
    }

    private nonisolated static func sweep(_ panel: NotificationCenterPanel) throws(NotificationCenterPanel.Failure) {
        defer { panel.close() }
        try open(panel)
        var sweep = NotificationCenterSweep()
        // A night's sleep in the middle is no time spent, or the run would end in a restart.
        let start = SuspendingClock.now
        while true {
            // Before the look: the time a slow answer takes is not time that the list stood still.
            let time = SuspendingClock.now - start
            let (look, button) = NotificationCenterSweep.look(
                at: panel.list,
                isButton: { $0.role == kAXButtonRole && buttonNames.contains($0.string(kAXDescriptionAttribute) ?? "") },
                // One id for every alert: a stack of them gets another one when it grows.
                id: { $0.role == kAXGroupRole ? ($0.isAlert ? "alert" : $0.identifier ?? "") : nil }
            )
            switch sweep.next(look, at: time) {
            case .wait:
                NotificationCenterPanel.wait(0.015) { false }
            case .press:
                button?.press()
            case .reopen:
                try open(panel)
            case .chooseInMenu:
                panel.chooseInMenu(menuItemNames)
            case .done:
                return
            case .stuck:
                throw .init(reason: "notifications stayed in Notification Center")
            }
        }
    }

    /// Opens the panel once nothing is on screen: the panel closes first, the user's own too,
    /// and a banner of macOS goes by itself after five seconds and a bit.
    private nonisolated static func open(_ panel: NotificationCenterPanel) throws(NotificationCenterPanel.Failure) {
        panel.close()
        if panel.isAlertOnScreen { throw .init(reason: "an alert is on screen") }
        guard NotificationCenterPanel.wait(6, every: 0.1, until: { !panel.isOnScreen }) else {
            throw .init(reason: "a banner stays on screen")
        }
        try panel.open()
    }
}
