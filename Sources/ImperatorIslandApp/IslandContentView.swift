import AppKit
import IslandCore
import SwiftUI
import os

/// AppKit resizes a panel's content view, but `NSHostingView` keeps laying the
/// SwiftUI tree out at its own idea of the size. Forcing the hosted view to the
/// container's bounds on every layout keeps the island at the top of the window.
final class IslandContentView: NSView {
    private let hosting: IslandHostingView
    /// Called when the pointer moves over the island's window, enters it or leaves it. The
    /// global monitors see moves that go to other apps; this sees the ones that land here,
    /// so the form test follows the pointer without a timer.
    var onPointerMoved: (() -> Void)?
    private var pointerArea: NSTrackingArea?

    init(rootView: IslandView) {
        self.hosting = IslandHostingView(rootView: rootView)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        hosting.frame = bounds
        hosting.autoresizingMask = [.width, .height]
        addSubview(hosting)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let pointerArea { removeTrackingArea(pointerArea) }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.activeAlways, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        pointerArea = area
    }

    override func mouseMoved(with event: NSEvent) { onPointerMoved?() }
    override func mouseEntered(with event: NSEvent) { onPointerMoved?() }
    override func mouseExited(with event: NSEvent) { onPointerMoved?() }

    override func layout() {
        super.layout()
        hosting.frame = bounds
        // The whole island, glass included, is scaled by one layer transform around
        // the top centre. Scaling in SwiftUI left the glass at its full size while the
        // text inside moved, which read as the content sliding out of the pill.
        guard let layer = hosting.layer else { return }
        layer.anchorPoint = CGPoint(x: 0.5, y: 1)
        layer.position = CGPoint(x: bounds.midX, y: bounds.maxY)
    }

    /// Draws the island at one scale and one opacity, with no animation. Used for the
    /// frame an entry starts from, and to put the layer back to neutral after an exit.
    func setPresented(scale: CGFloat, opacity: Float) {
        // A running shrink or fade would keep drawing over the values set here, then
        // jump back when it ended.
        hosting.layer?.removeAnimation(forKey: "islandScale")
        hosting.layer?.removeAnimation(forKey: "islandFade")
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        hosting.layer?.transform = CATransform3DMakeScale(scale, scale, 1)
        hosting.layer?.opacity = opacity
        CATransaction.commit()
    }

    /// The one animation of the whole island: scale, plus a fade when one is given. The
    /// entry passes both ends of the fade and the exit only its end.
    /// `start` is only given by an entry, which has to begin at the entry scale even
    /// when a layout has already reset the layer to full size. Otherwise the animation
    /// starts where the eye already sees it, so a close that lands mid entry continues
    /// from the presented scale. The vertical lift is not here: it is a window move,
    /// because the panel clips anything drawn above its own top edge.
    func animateScale(
        to scale: CGFloat,
        from start: CGFloat? = nil,
        duration: TimeInterval,
        fade: (from: Float?, to: Float)? = nil
    ) {
        guard let layer = hosting.layer else { return }
        let from = start ?? (layer.presentation()?.value(forKeyPath: "transform.scale") as? CGFloat) ?? 1
        let animation = CABasicAnimation(keyPath: "transform.scale")
        animation.fromValue = from
        animation.toValue = scale
        animation.duration = duration
        animation.timingFunction = Self.timingFunction
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.transform = CATransform3DMakeScale(scale, scale, 1)
        layer.add(animation, forKey: "islandScale")
        if let fade {
            // An entry that is cut short by a close must fade from what the eye can
            // see, so a missing start is read from the presentation layer.
            let fadeAnimation = CABasicAnimation(keyPath: "opacity")
            fadeAnimation.fromValue = fade.from ?? layer.presentation()?.opacity ?? layer.opacity
            fadeAnimation.toValue = fade.to
            fadeAnimation.duration = duration
            fadeAnimation.timingFunction = Self.timingFunction
            layer.opacity = fade.to
            layer.add(fadeAnimation, forKey: "islandFade")
        }
        CATransaction.commit()
    }

    /// One curve for the glass and the window, in both SwiftUI and Core Animation.
    static let timingFunction = CAMediaTimingFunction(
        controlPoints: Float(IslandMotion.controlPoint1.x),
        Float(IslandMotion.controlPoint1.y),
        Float(IslandMotion.controlPoint2.x),
        Float(IslandMotion.controlPoint2.y)
    )

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func handlePillClicks(isCollapsed: @escaping () -> Bool, onClick: @escaping (Int) -> Void) {
        hosting.isCollapsed = isCollapsed
        hosting.onPillClick = onClick
    }

    func handleHitShape(isExpanded: @escaping () -> Bool) {
        hosting.isExpanded = isExpanded
    }

    /// Where the hosted SwiftUI tree actually sits inside the window, for the morph
    /// probe: the window being centred says nothing about the content being centred.
    var hostingFrame: NSRect { hosting.frame }

    /// The view the list is drawn in, for turning an event position into a row.
    var hostingView: NSView { hosting }

    #if PROBES
    /// The scale the island is being drawn at right now, mid animation included.
    var presentedScale: CGFloat {
        (hosting.layer?.presentation()?.value(forKeyPath: "transform.scale") as? CGFloat) ?? 1
    }
    #endif
}
