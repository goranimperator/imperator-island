import Foundation

/// What a click on the pill means.
public enum PillClickDecision: Equatable, Sendable {
    /// A single click, which may still become a double click. The caller waits, then
    /// asks again with `waitElapsed`.
    case waitForSecondClick(seconds: TimeInterval)
    /// The wait finished without a second click: open the sender app.
    case openApp
    /// A double click: show the queue list.
    case showList
    /// Nothing to do, either because a click arrived while one was already waiting or
    /// because the wait had already been cancelled.
    case ignore
}

/// The rule behind the pill's clicks, kept apart from the model so it can be exercised
/// without a window, a mouse or a clock: a single click waits, a second click within
/// the wait turns into the list, and a cancelled wait never opens anything.
public struct PillClickState: Sendable {
    private var waiting = false

    public init() {}

    public var isWaiting: Bool { waiting }

    /// A click on the pill, with the event's click count.
    public mutating func click(count: Int, doubleClickInterval: TimeInterval) -> PillClickDecision {
        if count >= 2 {
            // Whatever the first click scheduled is the first half of this one.
            waiting = false
            return .showList
        }
        guard count == 1 else { return .ignore }
        guard !waiting else { return .ignore }
        waiting = true
        return .waitForSecondClick(seconds: ClickPolicy.singleClickWait(doubleClickInterval: doubleClickInterval))
    }

    /// The wait finished. Only a click that is still waiting opens the app.
    public mutating func waitElapsed() -> PillClickDecision {
        guard waiting else { return .ignore }
        waiting = false
        return .openApp
    }

    /// The island closed, was dismissed or lost its item while a click was waiting.
    /// Returns true when there was a wait to cancel.
    @discardableResult
    public mutating func cancelWait() -> Bool {
        let wasWaiting = waiting
        waiting = false
        return wasWaiting
    }
}
