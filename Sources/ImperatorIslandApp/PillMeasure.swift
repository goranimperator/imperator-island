import AppKit
import IslandCore
import SwiftUI

/// Measures the collapsed pill offscreen, the same way the controller measures the
/// content before it sizes the panel. The plan fixed the pill height as a provisional
/// number, so this is how the real one is read once: at the narrowest width, at a
/// middle width and at the hard cap, with a title and a summary long enough to be cut.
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
        let item = IslandModel.Item(id: -1, notification: sample, appName: "Mail")

        print("collapsedHeight in use: \(IslandMetrics.collapsedHeight) pt")
        let widths: [CGFloat] = [
            IslandLayout.collapsedMinWidth,
            (IslandLayout.collapsedMinWidth + IslandLayout.collapsedMaxWidth) / 2,
            IslandLayout.collapsedMaxWidth
        ]
        for width in widths {
            let probe = NSHostingView(rootView: CollapsedPill(item: item))
            probe.frame = NSRect(x: 0, y: 0, width: width, height: 0)
            probe.layoutSubtreeIfNeeded()
            let fitted = probe.fittingSize
            print("width \(Int(width)) pt: height \(fitted.height) pt, width used \(fitted.width) pt")
        }
        exit(0)
    }
}
