/// Clear all in Notification Center's own panel: what to do next, from what the panel shows.
///
/// Its Clear All button takes everything at once, and the sending apps are not told. It
/// stands under the new notifications and takes only the ones below it, which have been
/// shown before. Closing the panel is what makes the new ones seen, so they go the next
/// time it opens, with whatever joined them until then. Alerts stay above the button however
/// often the panel closes, and only the panel's menu takes them. Each row could be closed by
/// itself instead, but then its app is told: one that was quit starts and comes to the front.
public struct NotificationCenterSweep: Sendable {
    public enum Look: Equatable, Sendable {
        /// The ids of the new rows, which stand above the button, and whether the button is
        /// there, which says that there are seen ones below it.
        case list(new: Set<String>, hasButton: Bool)
        /// An open panel without notifications.
        case empty
        /// No panel, one on its way up or down, or one that cannot be read.
        case nothing
    }

    public enum Step: Equatable, Sendable {
        case wait
        /// Press the Clear All button.
        case press
        /// Close the panel and open it again.
        case reopen
        /// Choose Clear All Notifications in the menu, which shows on screen for a moment.
        case chooseInMenu
        /// All that was there has gone.
        case done
        /// The notifications stay, whatever is done.
        case stuck
    }

    /// The new rows of the first list that stood still. New rows that come later are left alone.
    private var wanted: Set<String>?
    private var last: Look?
    /// When `last` was first seen.
    private var since: Duration = .zero
    /// The last press or choice in this opening of the panel.
    private var pressedAt: Duration?
    private var steps = 0

    public init() {}

    /// `time` is how far into the run the look was taken.
    public mutating func next(_ look: Look, at time: Duration) -> Step {
        guard time < .seconds(10) else { return .stuck }
        if look != last {
            last = look
            since = time
        }
        let age = time - since
        // Rows can arrive a moment after the window. After a press there are none to wait for.
        let isSettled = age >= (pressedAt == nil ? .milliseconds(350) : .milliseconds(100))

        switch look {
        case .nothing:
            return age >= .milliseconds(500) ? take(.reopen) : .wait
        case .empty:
            return isSettled ? .done : .wait
        case .list(let new, let hasButton):
            if wanted == nil {
                guard age >= .milliseconds(100) else { return .wait }
                wanted = new
                if !new.isEmpty { return take(.reopen) }
            }
            // The panel has been closed since, so what is still new is an alert.
            let hasAlert = wanted?.isDisjoint(with: new) == false
            guard hasAlert || hasButton else { return isSettled ? .done : .wait }
            if hasAlert, age < .milliseconds(100) { return .wait }
            if let pressedAt, time - pressedAt < .milliseconds(500) { return .wait }
            pressedAt = time
            return take(hasAlert ? .chooseInMenu : .press)
        }
    }

    private mutating func take(_ step: Step) -> Step {
        // The menu is tried twice at most, since it can be seen.
        steps += step == .chooseInMenu ? 2 : 1
        guard steps <= 6 else { return .stuck }
        if step == .reopen {
            // Closing and opening can take seconds, which say nothing about the next look.
            last = nil
            pressedAt = nil
        }
        return step
    }

    /// Reads the list from the top down to the button. `list` is empty when the panel says that
    /// it holds nothing, and nil when that cannot be told. `id` is nil for what is no
    /// notification, such as the heading.
    public static func look<Item>(
        at list: [Item]?, isButton: (Item) -> Bool, id: (Item) -> String?
    ) -> (look: Look, button: Item?) {
        guard let list else { return (.nothing, nil) }
        guard !list.isEmpty else { return (.empty, nil) }
        var new: Set<String> = []
        for item in list {
            if isButton(item) { return (.list(new: new, hasButton: true), item) }
            if let id = id(item) { new.insert(id) }
        }
        return (new.isEmpty ? .nothing : .list(new: new, hasButton: false), nil)
    }
}
