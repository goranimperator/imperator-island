import SwiftUI

/// Spring parameters shared by the window geometry and the content, so the island
/// moves as one object. Tuned to Apple's expansion: quick out, soft settle,
/// small overshoot, never bouncy.
enum IslandMotion {
    static let duration: Double = 0.36
    /// `bounce` is the modern spelling of 1 - dampingFraction, so 0.20 is the same
    /// 0.80 damping the island was tuned with.
    static let bounce: Double = 0.20
    static var animation: Animation { .spring(duration: duration, bounce: bounce) }
}

enum IslandMetrics {
    static let collapsedWidth: CGFloat = 208
    static let collapsedHeight: CGFloat = 34
    static let expandedWidth: CGFloat = 300
    static let topMargin: CGFloat = 17
    static let cornerCollapsed: CGFloat = 17
    static let cornerExpanded: CGFloat = 26
}

struct Spring {
    var value: CGFloat
    var target: CGFloat
    var velocity: CGFloat = 0
    let stiffness: CGFloat
    let damping: CGFloat

    init(value: CGFloat, stiffness: CGFloat = 320, damping: CGFloat = 26) {
        self.value = value
        self.target = value
        self.stiffness = stiffness
        self.damping = damping
    }

    mutating func step(dt: CGFloat) -> CGFloat {
        let force = -stiffness * (value - target) - damping * velocity
        velocity += force * dt
        value += velocity * dt
        if abs(value - target) < 0.15 && abs(velocity) < 0.5 {
            value = target
            velocity = 0
        }
        return value
    }

    var isSettled: Bool { value == target && velocity == 0 }
}
