#if PROBES
import AppKit
import IslandCore
import SwiftUI

/// Measures the collapsed banner offscreen, the same way the controller measures the
/// content before it sizes the panel: at the banner width, with a title and a summary long
/// enough to be cut. `IslandLayout.bannerMaxHeight` is the number it should agree with.
///
/// Run with `--probe-pill-height`. It prints and exits before the app touches the
/// status item or the panels, so it can run beside the installed copy.
@MainActor
enum PillMeasure {
    private static let longTitle = String(repeating: "W", count: 160)
    private static let longSummary = String(repeating: "m", count: 240)

    static func run() -> Never {
        _ = NSApplication.shared

        let sample = IslandNotification(
            id: -1,
            bundleIdentifier: "com.apple.mail",
            title: longTitle,
            subtitle: "",
            body: longSummary,
            deliveredAt: .now
        )
        let item = IslandModel.Item(notification: sample, appName: "Mail")

        print("collapsedHeight in use: \(IslandMetrics.collapsedHeight) pt")
        let probe = NSHostingView(rootView: CollapsedPill(item: item))
        probe.frame = NSRect(x: 0, y: 0, width: IslandLayout.bannerWidth, height: 0)
        probe.layoutSubtreeIfNeeded()
        let fitted = probe.fittingSize
        print("width \(Int(IslandLayout.bannerWidth)) pt: height \(fitted.height) pt, width used \(fitted.width) pt")
        exit(0)
    }
}
#endif
