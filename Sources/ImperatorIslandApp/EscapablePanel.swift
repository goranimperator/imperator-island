import AppKit

/// A panel that can take the keyboard and closes on Escape. The island and the menu bar
/// panel are both this, so the two cannot disagree about what Escape does.
class EscapablePanel: NSPanel {
    /// The key code of Escape (`kVK_Escape`).
    private static let escapeKeyCode: UInt16 = 53

    var onEscape: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == Self.escapeKeyCode {
            onEscape?()
        } else {
            super.keyDown(with: event)
        }
    }

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }
}
