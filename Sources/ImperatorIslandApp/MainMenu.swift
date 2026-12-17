import AppKit
import IslandCore

/// The menu an accessory app never shows but still needs: without it Cmd W, Cmd M and Cmd Q
/// do nothing in Settings and About.
@MainActor
final class MainMenu: NSObject, NSMenuItemValidation {
    static let shared = MainMenu()

    func install() {
        let app = NSMenu(title: AppIdentity.name)
        app.addItem(item("Quit \(AppIdentity.name)", #selector(quit), "q", target: self))
        let window = NSMenu(title: "Window")
        window.addItem(item("Close", #selector(NSWindow.performClose(_:)), "w", target: nil))
        window.addItem(item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m", target: nil))

        let bar = NSMenu()
        for menu in [app, window] {
            let holder = NSMenuItem(title: menu.title, action: nil, keyEquivalent: "")
            holder.submenu = menu
            bar.addItem(holder)
        }
        NSApp.mainMenu = bar
    }

    private func item(_ title: String, _ action: Selector, _ key: String, target: AnyObject?) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = target
        return item
    }

    @objc private func quit() { NSApp.terminate(nil) }

    /// The open list takes the keyboard while another app is the active one. Cmd Q is then
    /// meant for that app, not for this one.
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool { NSApp.isActive }
}

/// Makes this app the active one, so its window gets the keyboard.
///
/// `NSApp.activate()` is a request that macOS may turn down for an app that is not active,
/// and the window then sits in front while Cmd W goes to the app behind it. Opening an app
/// is not turned down, so this app then opens itself, which raises the copy that runs.
@MainActor
enum AppActivation {
    static func bringForward() {
        NSApp.activate()
        Task {
            try? await Task.sleep(for: .milliseconds(150))
            guard !NSApp.isActive else { return }
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = true
            _ = try? await NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration)
        }
    }
}
