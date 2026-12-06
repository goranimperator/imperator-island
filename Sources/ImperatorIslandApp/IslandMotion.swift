import SwiftUI

/// Spring parameters shared by the window geometry and the content, so the island
/// moves as one object. Tuned to Apple's expansion: quick out, soft settle,
/// small overshoot, never bouncy.
enum IslandMotion {
    /// The morph between pill and list, both directions, start to settle.
    static let duration: Double = 0.30
    /// `bounce` is the modern spelling of 1 - dampingFraction, so 0.20 is the same
    /// 0.80 damping the island was tuned with.
    static let bounce: Double = 0.20
    static var animation: Animation { .spring(duration: duration, bounce: bounce) }

    // The table in Sanningens siffror, one value per movement.
    static let pillIn = Animation.smooth(duration: 0.30)
    /// The same entry, as a plain duration for the layer transform that scales the whole
    /// island, glass included. 0.30 s, the same as the morph and the exit.
    static let pillInDuration: Double = 0.30
    static let widthChange = Animation.smooth(duration: 0.22)
    static let hover = Animation.interactiveSpring(response: 0.22, dampingFraction: 0.7)
    static let rowIn = Animation.spring(response: 0.20, dampingFraction: 0.90)
    static let rowOut = Animation.spring(response: 0.20, dampingFraction: 0.90)
    static let panelClose = Animation.smooth(duration: 0.24)
    static let reduceMotion = Animation.linear(duration: 0.12)
    static let rowInStagger: Double = 0.018
}

enum IslandMetrics {
    static let collapsedWidth: CGFloat = 208
    /// Measured, not guessed: 43 pt from `NSHostingView.fittingSize` on a maximal
    /// text line. The checklist's Sanningens siffror carry the same number.
    static let collapsedHeight: CGFloat = 43
    static let expandedWidth: CGFloat = 300
    static let topMargin: CGFloat = 17
}
