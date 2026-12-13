import AppKit

/// Menu bar only app: it owns its status item and panels directly, so there is no
/// SwiftUI scene to launch. A SwiftUI `App` with only `Settings` never delivered
/// `applicationDidFinishLaunching`, which left the watcher and the status item
/// unstarted, so the app starts AppKit itself.
@main
enum ImperatorIslandMain {
    /// `NSApplication.delegate` is weak, this keeps the delegate alive.
    private static var delegate: AppDelegate?

    @MainActor
    static func main() {
        if CommandLine.arguments.contains("--probe-pill-height") {
            PillMeasure.run()
        }
        // Before the delegate exists: it reads its settings when it is built, and the
        // values saved under the old bundle id must be in place by then.
        DefaultsMigration.run()
        let app = NSApplication.shared
        let delegate = AppDelegate()
        Self.delegate = delegate
        app.delegate = delegate
        app.run()
    }
}
