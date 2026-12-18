import IslandCore
import SwiftUI

struct MenuPanelView: View {
    @Bindable var app: AppDelegate

    var body: some View {
        // No status band. The reader's state lives in Settings, with the explanation
        // and both access buttons. Repeating the sentence here only gave the menu a
        // second place to say the same thing.
        VStack(spacing: 0) {
            header
            Divider()
            DisplayChoices(showsNotes: false, backgroundOnly: true)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .tint(AppColors.brand)
            Divider()
            footer
        }
        .frame(width: MenuPanelMetrics.width)
        .background(Color.black.opacity(0.15))
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(nsImage: MenuBarIcon.make(size: 16))
                .renderingMode(.template)
                .foregroundStyle(.primary)
            Text(verbatim: AppIdentity.name)
                .font(.headline)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var footer: some View {
        HStack(spacing: 6) {
            LaunchAtLoginToggle()
            Spacer(minLength: 0)
            HoverButton(action: { app.openSettings() }) {
                HStack(spacing: 4) {
                    Image(systemName: "gear")
                    Text("Settings")
                }
                .font(.caption)
            }
            HoverButton(action: { AboutPanel.show() }) {
                Text("About").font(.caption)
            }
            .help("About \(AppIdentity.name)")
            HoverButton(action: { NSApp.terminate(nil) }) {
                Text("Quit").font(.caption)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}
