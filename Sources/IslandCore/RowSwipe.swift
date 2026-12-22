import CoreGraphics
import Foundation

/// A list row being swiped left to clear it, the way a notification is on the iOS lock
/// screen: the row gets narrower from the right while its Clear pill grows beside it.
///
/// `reveal` is how far the row has given way, in points, and it is what both views read:
/// the row is `width - reveal` wide and the pill is `reveal - gap` wide. The row follows the
/// finger one to one, all the way to the row's width, so a release is judged by what the eye
/// sees: let go with the row 60 % across and it clears.
public struct RowSwipe: Equatable, Sendable {
    /// What a release does.
    public enum Release: Equatable, Sendable {
        case snapClosed
        case snapOpen
        /// The row was 60 % across, or a fast swipe would have coasted it there: cleared.
        case clear
    }

    /// A release with the row this far across, as a share of its width, clears it.
    public static let commitFraction: CGFloat = 0.6
    /// How far a released swipe coasts, in seconds of its speed at the release. Apple's
    /// projection from Designing Fluid Interfaces (WWDC 2018) at UIScrollView's normal
    /// deceleration rate, 0.998 a millisecond: about half a second. A fast swipe that lets go
    /// short of 60 % clears when its coast would carry the row past it.
    public static let coastTime: CGFloat = 0.998 / (1 - 0.998) / 1000
    /// A release this fast, in either direction, decides open or closed on its own.
    public static let snapVelocity: CGFloat = 500
    /// A gap this long between two events means the fingers rested in between: a moving
    /// trackpad gesture reports at least every 16 ms. The speed starts again from zero, so a
    /// row held short of 60 % and let go does not coast on the speed it had a moment earlier.
    public static let restInterval: TimeInterval = 0.05

    /// The reveal when the pill sits open.
    public let openReveal: CGFloat
    /// Where the row is drawn now. Zero is closed.
    public private(set) var reveal: CGFloat = 0
    public private(set) var isOpen = false
    public private(set) var isDragging = false

    private var velocity: CGFloat = 0
    private var lastTime: TimeInterval?

    public init(openReveal: CGFloat = IslandLayout.rowSwipeReveal) {
        self.openReveal = openReveal
    }

    public mutating func begin() {
        isDragging = true
        reveal = isOpen ? openReveal : 0
        velocity = 0
        lastTime = nil
    }

    /// Moves with the finger. `dx` is positive for fingers moving left.
    public mutating func drag(by dx: CGFloat, at time: TimeInterval, rowWidth: CGFloat) {
        guard isDragging else { return }
        reveal = min(max(0, reveal + dx), rowWidth)
        if let lastTime, time > lastTime {
            let interval = time - lastTime
            if interval > Self.restInterval { velocity = 0 }
            velocity = 0.6 * velocity + 0.4 * (dx / CGFloat(interval))
        }
        lastTime = time
    }

    /// The fingers lifted. Sets where the row comes to rest and says what to do.
    public mutating func end(rowWidth: CGFloat) -> Release {
        guard isDragging else { return isOpen ? .snapOpen : .snapClosed }
        isDragging = false
        // The coast counts only once the pill is nearly out, so a short flick opens the row
        // rather than clearing it.
        let coast = reveal > openReveal * 0.8 ? max(velocity, 0) * Self.coastTime : 0
        let outcome: Release
        if reveal + coast >= Self.commitFraction * rowWidth {
            outcome = .clear
        } else if velocity <= -Self.snapVelocity {
            outcome = .snapClosed
        } else if velocity >= Self.snapVelocity {
            outcome = .snapOpen
        } else {
            outcome = reveal >= openReveal / 2 ? .snapOpen : .snapClosed
        }
        switch outcome {
        case .clear:
            clear(rowWidth: rowWidth)
        case .snapOpen:
            isOpen = true
            reveal = openReveal
        case .snapClosed:
            isOpen = false
            reveal = 0
        }
        return outcome
    }

    /// The pill takes the whole row: a full swipe did it, or a press on Clear.
    public mutating func clear(rowWidth: CGFloat) {
        isOpen = false
        isDragging = false
        reveal = rowWidth
    }

    /// Back to closed without a gesture: another row opened, or the list closed.
    public mutating func close() {
        isOpen = false
        isDragging = false
        reveal = 0
    }
}

/// A trackpad gesture belongs to one axis from its first events to its last. A swipe that
/// starts sideways never scrolls the list, and one that starts up or down never swipes a
/// row, however much it wanders on the way.
public struct SwipeAxisLock: Equatable, Sendable {
    public enum Axis: Equatable, Sendable {
        case horizontal
        case vertical
    }

    /// Travel before the axis is decided. Small enough to decide at once, large enough
    /// that the first pixel of noise does not.
    public static let decisionTravel: CGFloat = 4
    /// Sideways has to win by this much, so a diagonal stroke goes to the list.
    public static let horizontalBias: CGFloat = 1.5

    public private(set) var axis: Axis?
    private var sideways: CGFloat = 0
    private var vertical: CGFloat = 0

    public init() {}

    public mutating func reset() {
        axis = nil
        sideways = 0
        vertical = 0
    }

    /// Feeds one event of a gesture and returns the axis once it is decided.
    @discardableResult
    public mutating func feed(dx: CGFloat, dy: CGFloat) -> Axis? {
        if let axis { return axis }
        sideways += abs(dx)
        vertical += abs(dy)
        guard sideways + vertical >= Self.decisionTravel else { return nil }
        axis = sideways >= vertical * Self.horizontalBias ? .horizontal : .vertical
        return axis
    }
}
