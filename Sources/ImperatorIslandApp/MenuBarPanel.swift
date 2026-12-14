import AppKit

enum MenuPanelMetrics {
    static let width: CGFloat = 340
    static let cornerRadius: CGFloat = 18.25
    static let gapBelowMenuBar: CGFloat = 2
    static let screenEdgeInset: CGFloat = 8
}

final class MenuBarPanel: EscapablePanel {}

/// The brandbook panel background: a popover material clipped to an 18.25pt
/// circular corner. Circular, not continuous, matches the system's own menu bar
/// panels, and the 0.75pt overshoot compensates for the material blending its edge.
final class MenuBarPanelBackground: NSVisualEffectView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        material = .popover
        blendingMode = .behindWindow
        state = .active
        wantsLayer = true
        layer?.cornerRadius = MenuPanelMetrics.cornerRadius
        layer?.cornerCurve = .circular
        layer?.masksToBounds = true
    }

    required init?(coder: NSCoder) {
        nil
    }
}
