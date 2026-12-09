import SwiftUI

/// One timing for every island animation: 0.30 s, ease out.
///
/// These were springs. A spring keeps moving after its nominal duration, so a 0.30 s
/// spring was still settling near 0.9 s and the morph read as slow and soft. Ease out
/// stops when the clock says so, which is what makes the island feel snappy.
enum IslandMotion {
    /// The morph between pill and list, both directions, start to settle.
    static let duration: Double = 0.30
    /// A steep ease out: most of the movement happens in the first third, then it
    /// settles. The plain `.easeOut` curve was still at 68 percent at half the time,
    /// which read as stiff. These are the same control points in SwiftUI and in Core
    /// Animation, so the glass and the window move on one curve.
    static let controlPoint1 = (x: 0.16, y: 1.0)
    static let controlPoint2 = (x: 0.30, y: 1.0)
    static var animation: Animation {
        .timingCurve(controlPoint1.x, controlPoint1.y, controlPoint2.x, controlPoint2.y, duration: duration)
    }

    /// The entry, as a SwiftUI animation and as a plain duration for the layer
    /// transform that scales the whole island, glass included.
    static let pillIn = Animation.timingCurve(0.16, 1.0, 0.30, 1.0, duration: 0.30)
    static let pillInDuration: Double = 0.30
    static let widthChange = Animation.timingCurve(0.16, 1.0, 0.30, 1.0, duration: 0.30)
    static let hover = Animation.timingCurve(0.16, 1.0, 0.30, 1.0, duration: 0.30)
    static let rowIn = Animation.timingCurve(0.16, 1.0, 0.30, 1.0, duration: 0.30)
    static let rowOut = Animation.timingCurve(0.16, 1.0, 0.30, 1.0, duration: 0.30)
    static let panelClose = Animation.timingCurve(0.16, 1.0, 0.30, 1.0, duration: 0.30)
    static let reduceMotion = Animation.linear(duration: 0.12)
}

enum IslandMetrics {
    static let collapsedWidth: CGFloat = 208
    /// Measured, not guessed: 43 pt from `NSHostingView.fittingSize` on a maximal
    /// text line. The checklist's Sanningens siffror carry the same number.
    static let collapsedHeight: CGFloat = 43
    static let expandedWidth: CGFloat = 300
    static let topMargin: CGFloat = 17
}
