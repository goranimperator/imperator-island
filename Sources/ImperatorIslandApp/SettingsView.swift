import IslandCore
import Observation
import SwiftUI

struct SettingsView: View {
    /// The size of the settings window, which the window and the view both use.
    static let size = CGSize(width: 560, height: 680)

    let app: AppDelegate
    @Bindable private var settings = AppSettings.shared
    @AppStorage(IslandBackground.storageKey) private var background = IslandBackground.default.rawValue

    /// One page, no tabs. Which apps reach the island is decided in System Settings,
    /// under Notifications, so a switch for each app here only repeated that setting
    /// and could disagree with it.
    var body: some View {
        general
            .frame(width: Self.size.width, height: Self.size.height)
            // Imperator red for everything that draws a selection, a switch or a link, not
            // the system accent.
            .tint(AppColors.brand)
    }

    private var general: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                section("Display") {
                    ChoiceButtons(
                        title: "Keep on screen",
                        choices: AppSettings.allowedSeconds.map { (id: $0, title: "\($0)s") },
                        selection: $settings.displaySeconds
                    )
                    Text("The banner collapses on its own after this many seconds. An open list stays until you close it.")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    ChoiceButtons(
                        title: "Max pills",
                        choices: IslandLayout.visibleRowChoices.map { (id: $0, title: "\($0)") },
                        selection: $settings.visibleRows
                    )
                    Text("The list shows this many pills at once. With more, it scrolls; with fewer, all of them show and the list does not scroll.")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    ChoiceButtons(
                        title: "Background",
                        choices: IslandBackground.allCases.map { (id: $0.rawValue, title: $0.title) },
                        selection: $background
                    )
                    Text("Glass is clear Liquid Glass and follows the Liquid Glass slider in System Settings, Appearance. Frost is frosted glass. Dark frost is frosted glass over a dark fill.")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack {
                        LaunchAtLoginToggle()
                        Spacer(minLength: 0)
                    }
                }

                section("Access") {
                    HStack(spacing: 8) {
                        Image(systemName: app.state.isReady ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(app.state.isReady ? AppColors.brand : AppColors.error)
                        Text(verbatim: app.state.sentence)
                            .font(.system(size: 12, weight: .medium))
                        Spacer(minLength: 0)
                    }

                    Text("macOS keeps every delivered notification in a store that only an app with Full Disk Access can read. Grant it once, then come back here.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack {
                        Button("Open Full Disk Access settings") { app.openFullDiskAccess() }
                        Button("Check again") { app.checkAccessAgain() }
                    }
                }

                section("Native banners") {
                    Text("To keep the island as the only place a notification appears, open Notifications in System Settings, pick each app, and switch off Desktop. Leave Allow notifications and Notification Center on: with them off macOS never delivers the notification, so nothing is left for the island to read.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Open Notifications settings") { app.openNotificationSettings() }
                }

                section("Updates") {
                    UpdateRows()
                }

                section("Try it") {
                    HStack {
                        Button("Test notification") { app.testNotification() }
                        Spacer(minLength: 0)
                    }
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: title.uppercased())
                .font(.system(size: 10, weight: .bold))
                .tracking(0.6)
                .foregroundStyle(.secondary)
            content()
        }
    }
}
