import AppKit

/// A panel that can take the keyboard and closes on Escape: the island. The menu bar panel
/// is the brandbook's own class (6.1), which closes on Escape the same way.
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
