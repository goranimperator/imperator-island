import Foundation
import NotifyCore

/// Keeps the last few swipe gestures on disk so a physical trackpad test can be
/// read back afterwards. Unified logging drops NSLog from a bundled app, and the
/// sign of a scroll event is exactly the thing that needs evidence.
enum GestureLog {
    private static let maxLines = 200

    static func record(raw: CGFloat, inverted: Bool, eventDelta: CGFloat, accumulated: CGFloat, action: IslandSwipeAction) {
        AppPaths.ensureSupportDirectory()
        let url = AppPaths.supportDirectory.appendingPathComponent("gestures.log")
        let stamp = ISO8601DateFormatter().string(from: Date())
        let line = String(
            format: "%@ raw=%.1f inverted=%@ normalised=%.1f accumulated=%.1f action=%@",
            stamp,
            Double(raw),
            inverted ? "true" : "false",
            Double(eventDelta),
            Double(accumulated),
            action == .dismiss ? "dismiss" : "expand"
        )
        var lines = (try? String(contentsOf: url, encoding: .utf8))?
            .split(separator: "\n")
            .map(String.init) ?? []
        lines.append(line)
        if lines.count > maxLines {
            lines.removeFirst(lines.count - maxLines)
        }
        try? Data((lines.joined(separator: "\n") + "\n").utf8).write(to: url, options: .atomic)
    }
}
