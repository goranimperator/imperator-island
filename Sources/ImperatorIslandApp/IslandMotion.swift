import IslandCore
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

    /// The same curve, evaluated in code. The window lift is moved once per frame from
    /// the display link, because a window frame animation does not run on the layer's
    /// clock. The duration comes from the caller, so the window and the layer can never
    /// disagree about how long the move takes. Bisection on x, since x(t) has no closed
    /// form here.
    static func progress(at elapsed: Double, duration: Double) -> Double {
        guard duration > 0 else { return 1 }
        let target = min(1, max(0, elapsed / duration))
        guard target > 0, target < 1 else { return target }
        func x(_ s: Double) -> Double {
            let u = 1 - s
            return 3 * u * u * s * controlPoint1.x + 3 * u * s * s * controlPoint2.x + s * s * s
        }
        var low = 0.0
        var high = 1.0
        for _ in 0 ..< 20 {
            let middle = (low + high) / 2
            if x(middle) < target { low = middle } else { high = middle }
        }
        let s = (low + high) / 2
        let u = 1 - s
        return 3 * u * u * s * controlPoint1.y + 3 * u * s * s * controlPoint2.y + s * s * s
    }

    /// The entry, as a SwiftUI animation and as a plain duration for the layer
    /// transform that scales the whole island, glass included.
    static let pillIn = Animation.timingCurve(0.16, 1.0, 0.30, 1.0, duration: 0.30)
    static let pillInDuration: Double = 0.30
    /// The width the entry starts from. Growing from zero made the first frames a
    /// dot, so the pill looked like it dropped in from nothing. It now starts at a
    /// readable width and only covers the rest of the way, while it fades in.
    static let entryStartWidth: CGFloat = 300
    /// How far above its rest position the island starts, and how far up it goes on the
    /// way out. The rest position is the menu bar plus `IslandMetrics.topMargin`; the
    /// pill drops the last 10 pt as it appears and lifts the same 10 pt when it leaves.
    static let entryLift: CGFloat = 10
    static let widthChange = Animation.timingCurve(0.16, 1.0, 0.30, 1.0, duration: 0.30)
    /// How much the island grows under the pointer. 1 is no hover effect. `hoverSlack`
    /// follows from it, so changing this one value is enough.
    static let hoverScale: CGFloat = 1
    /// Room the window keeps around the island on the sides and below it, so the grown
    /// island is not cut off at the window's edge: half the growth of the widest island,
    /// plus a margin.
    static let hoverSlack: CGFloat = hoverScale > 1 ? ceil(IslandLayout.listWidth * (hoverScale - 1) / 2) + 3 : 0
    static let hover = Animation.timingCurve(0.16, 1.0, 0.30, 1.0, duration: 0.30)
    static let rowIn = Animation.timingCurve(0.16, 1.0, 0.30, 1.0, duration: 0.30)
    static let rowOut = Animation.timingCurve(0.16, 1.0, 0.30, 1.0, duration: 0.30)
    static let panelClose = Animation.timingCurve(0.16, 1.0, 0.30, 1.0, duration: 0.30)
    static let reduceMotion = Animation.linear(duration: 0.12)
}

enum IslandMetrics {
    static let collapsedWidth: CGFloat = IslandLayout.bannerWidth
    /// The tallest a collapsed banner gets: a headline and two lines under it.
    static let collapsedHeight: CGFloat = IslandLayout.bannerMaxHeight
    static let expandedWidth: CGFloat = IslandLayout.listWidth
    static let topMargin: CGFloat = 11
}
