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
        #if PROBES
        if CommandLine.arguments.contains("--probe-pill-height") {
            PillMeasure.run()
        }
        #endif
        let app = NSApplication.shared
        let delegate = AppDelegate()
        Self.delegate = delegate
        app.delegate = delegate
        app.run()
    }
}
