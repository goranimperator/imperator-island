import IslandCore
import SwiftUI

struct MenuPanelView: View {
    /// Brandbook 5.1: the standard menu bar panel width.
    static let width: CGFloat = 340

    let app: AppDelegate

    var body: some View {
        // No status band. The reader's state lives in Settings, with the explanation
        // and both access buttons. Repeating the sentence here only gave the menu a
        // second place to say the same thing.
        VStack(spacing: 0) {
            header
            Divider()
            // Brandbook 7.20: the band label above the choice buttons.
            VStack(alignment: .leading, spacing: 8) {
                Text("Background".uppercased())
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                BackgroundChoices()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            Divider()
            footer
        }
        .frame(width: Self.width)
        .background(Color.black.opacity(0.15))
    }

    /// Brandbook 9.1: the app's own glyph and name, nothing else.
    private var header: some View {
        HStack(spacing: 8) {
            // Placed as drawn: the capsule's stroke leaves half a point of its 16pt
            // image empty on each side, measured on a capture of this panel, so the
            // glyph is drawn from the 16pt edge and 8pt from the name.
            Image(nsImage: MenuBarIcon.make(size: 16))
                .renderingMode(.template)
                .foregroundStyle(.primary)
                .padding(.horizontal, -0.5)
            Text(verbatim: AppIdentity.name)
                .font(.headline)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    /// Brandbook 9.2: Open at Login on the left, the actions on the right.
    private var footer: some View {
        HStack {
            LaunchAtLoginToggle()
            Spacer(minLength: 0)
            Button(action: { app.openSettings() }) {
                HStack(spacing: 4) {
                    Image(systemName: "gear")
                    Text("Settings")
                }
                .font(.caption)
            }
            .buttonStyle(PressedButtonStyle())
            Button(action: { AboutPanel.show() }) {
                Text("About").font(.caption)
            }
            .buttonStyle(PressedButtonStyle())
            .help("About \(AppIdentity.name)")
            Button(action: { NSApp.terminate(nil) }) {
                Text("Quit").font(.caption)
            }
            .buttonStyle(PressedButtonStyle())
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}
