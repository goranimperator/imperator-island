import ApplicationServices
import Foundation
import IslandCore

/// A click that lands in the right conversation, in any app.
///
/// macOS hands a click to the sending app together with data that only that app can read,
/// and only Notification Center may ask for it. So the click goes there: the same
/// notification is pressed in Notification Center, through Accessibility, and macOS does
/// the rest, also when the app is closed.
nonisolated enum NotificationCenterPress {
    enum Outcome: Equatable, Sendable {
        case pressed
        /// Cleared, or sorted under a name this app does not know.
        case missing
        case unavailable(String)
    }

    /// `away` is a point past every screen, measured from the top left.
    static func press(_ id: UUID, appName: String, away: CGPoint) async -> Outcome {
        do throws(NotificationCenterPanel.Failure) {
            return try await NotificationCenterPanel.use(away: away) { panel, answer in
                // Open already, or drawing a banner: nothing to open, and nothing to hide.
                if panel.isOnScreen {
                    let row = panel.firstOnScreen { $0.notificationID == id && !$0.isStack }
                    answer(.success(row.map(press) ?? .missing))
                    return
                }
                answer(Result { () throws(NotificationCenterPanel.Failure) in
                    try panel.open()
                    return pressRow(id, appName: appName, in: panel)
                })
                panel.close()
            }
        } catch {
            return .unavailable(error.reason)
        }
    }

    private static func press(_ row: AXUIElement) -> Outcome {
        row.press() ? .pressed : .unavailable("the row did not take the press")
    }

    private static func pressRow(_ id: UUID, appName: String, in panel: NotificationCenterPanel) -> Outcome {
        let end = ContinuousClock.now + .milliseconds(1500)
        var unfolded: Set<String> = []
        var lastChange = ContinuousClock.now
        var lastRows: [NotificationCenterRows.Row] = []
        // Every look walks the panel over IPC. Quick while rows are still arriving, slower
        // once they stop changing.
        var delay = 0.004
        while ContinuousClock.now < end {
            let elements = panel.list ?? []
            let rows = elements.map { element in
                let isStack = element.isStack
                return NotificationCenterRows.Row(
                    id: element.identifier ?? "",
                    isStack: isStack,
                    label: isStack ? element.string(kAXDescriptionAttribute) ?? "" : ""
                )
            }
            if rows != lastRows {
                lastRows = rows
                lastChange = .now
                delay = 0.004
            } else {
                delay = min(delay * 1.5, 0.03)
            }
            switch NotificationCenterRows.nextStep(in: rows, toward: id, appName: appName, unfolded: unfolded) {
            case .press(let index):
                return press(elements[index])
            case .unfold(let index):
                unfolded.insert(rows[index].id)
                elements[index].press()
            case .missing:
                // The rows arrive a moment after the window, and again after a stack unfolds.
                if ContinuousClock.now - lastChange > .milliseconds(350) { return .missing }
            }
            NotificationCenterPanel.wait(delay) { false }
        }
        return .missing
    }
}
