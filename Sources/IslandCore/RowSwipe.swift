import CoreGraphics
import Foundation

/// A list row being swiped left to clear it, the way a notification is on the iOS lock
/// screen: the row gets narrower from the right while its Clear pill grows beside it.
///
/// `reveal` is how far the row has given way, in points, and it is what both views read:
/// the row is `width - reveal` wide and the pill is `reveal - gap` wide. The finger moves
/// `raw`, one to one; past the open width the pill stretches against Apple's rubber band, so
/// a long pull feels heavier and heavier until it commits.
public struct RowSwipe: Equatable, Sendable {
    /// What a release does.
    public enum Release: Equatable, Sendable {
        case snapClosed
        case snapOpen
        /// A full swipe, or a flick: the row is cleared.
        case clear
    }

    /// UIScrollView's constant for the rubber band. Reverse engineered, and the same value
    /// in every analysis of it.
    public static let bandConstant: CGFloat = 0.55
    /// A pull this far across the row, as a share of its width, clears it on release.
    public static let commitFraction: CGFloat = 0.6
    /// A flick left this fast, in points per second, clears the row once it is past the open
    /// width, however short the pull was.
    public static let flickVelocity: CGFloat = 1100
    /// A release this fast, in either direction, decides open or closed on its own.
    public static let snapVelocity: CGFloat = 500

    /// The reveal when the pill sits open.
    public let openReveal: CGFloat
    /// Where the row is drawn now, resisted. Zero is closed.
    public private(set) var reveal: CGFloat = 0
    public private(set) var isOpen = false
    public private(set) var isDragging = false

    private var raw: CGFloat = 0
    private var velocity: CGFloat = 0
    private var lastTime: TimeInterval?

    public init(openReveal: CGFloat = IslandLayout.rowSwipeReveal) {
        self.openReveal = openReveal
    }

    /// Apple's rubber band: a pull of `distance` past the edge of a view `dimension` wide
    /// shows as this much, which approaches `dimension` and never reaches it.
    public static func rubberBand(_ distance: CGFloat, dimension: CGFloat) -> CGFloat {
        guard distance > 0, dimension > 0 else { return 0 }
        return (1 - 1 / (distance * bandConstant / dimension + 1)) * dimension
    }

    public mutating func begin() {
        isDragging = true
        raw = isOpen ? openReveal : 0
        reveal = raw
        velocity = 0
        lastTime = nil
    }

    /// Moves with the finger. `dx` is positive for fingers moving left.
    public mutating func drag(by dx: CGFloat, at time: TimeInterval, rowWidth: CGFloat) {
        guard isDragging else { return }
        raw = max(0, raw + dx)
        if let lastTime, time > lastTime {
            velocity = 0.6 * velocity + 0.4 * (dx / CGFloat(time - lastTime))
        }
        lastTime = time
        reveal = Self.shown(raw: raw, open: openReveal, rowWidth: rowWidth)
    }

    /// The fingers lifted. Sets where the row comes to rest and says what to do.
    public mutating func end(rowWidth: CGFloat) -> Release {
        guard isDragging else { return isOpen ? .snapOpen : .snapClosed }
        isDragging = false
        let outcome: Release
        if raw >= Self.commitFraction * rowWidth || (velocity >= Self.flickVelocity && raw > openReveal * 0.8) {
            outcome = .clear
        } else if velocity <= -Self.snapVelocity {
            outcome = .snapClosed
        } else if velocity >= Self.snapVelocity {
            outcome = .snapOpen
        } else {
            outcome = raw >= openReveal / 2 ? .snapOpen : .snapClosed
        }
        switch outcome {
        case .clear:
            isOpen = false
            reveal = rowWidth
        case .snapOpen:
            isOpen = true
            reveal = openReveal
        case .snapClosed:
            isOpen = false
            reveal = 0
        }
        return outcome
    }

    /// Back to closed without a gesture: another row opened, or the list closed.
    public mutating func close() {
        isOpen = false
        isDragging = false
        raw = 0
        reveal = 0
    }

    private static func shown(raw: CGFloat, open: CGFloat, rowWidth: CGFloat) -> CGFloat {
        guard raw > open else { return raw }
        return open + rubberBand(raw - open, dimension: max(rowWidth - open, 1))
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
