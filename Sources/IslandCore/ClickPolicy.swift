import Foundation

/// A single click on the pill may be the first half of a double click, so it waits
/// before it opens the app. The wait is the system double click interval, capped at
/// 0.35 s: long enough for the second click to arrive, short enough that opening an
/// app never feels stuck.
public enum ClickPolicy {
    public static let maxSingleClickWait: TimeInterval = 0.35

    public static func singleClickWait(doubleClickInterval: TimeInterval) -> TimeInterval {
        min(max(0, doubleClickInterval), maxSingleClickWait)
    }
}
