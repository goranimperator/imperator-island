import IslandCore
import Observation
import SwiftUI

struct SettingsView: View {
    /// The window is as wide as this, and as tall as the form, so no scrollbar shows.
    static let width: CGFloat = 560
    /// Only on a screen too short for the whole form does the page scroll.
    private static var maxHeight: CGFloat {
        (NSScreen.main?.visibleFrame.height ?? 900) - 80
    }

    let app: AppDelegate
    @Bindable private var settings = AppSettings.shared
    @AppStorage(IslandBackground.storageKey) private var background = IslandBackground.default.rawValue
    @State private var contentHeight: CGFloat = 0

    /// One page, no tabs. Which apps reach the island is decided in System Settings,
    /// under Notifications, so a switch for each app here only repeated that setting
    /// and could disagree with it.
    var body: some View {
        ScrollView {
            general
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
        }
        .scrollDisabled(contentHeight <= Self.maxHeight)
        .frame(width: Self.width, height: contentHeight > 0 ? min(contentHeight, Self.maxHeight) : nil)
        // Imperator red for everything that draws a selection or a switch, not the system
        // accent.
        .tint(AppColors.brand)
    }

    private var general: some View {
        VStack(alignment: .leading, spacing: 18) {
            section("Display") {
                ChoiceButtons(
                    title: "Keep on screen",
                    choices: AppSettings.allowedSeconds.map { (id: $0, title: "\($0)s") },
                    selection: $settings.displaySeconds
                )
                note("The banner collapses on its own after this many seconds. An open list stays until you close it.")

                ChoiceButtons(
                    title: "Max pills",
                    choices: IslandLayout.visibleRowChoices.map { (id: $0, title: "\($0)") },
                    selection: $settings.visibleRows
                )
                note("The list shows this many pills at once. With more, it scrolls; with fewer, all of them show and the list does not scroll.")

                ChoiceButtons(
                    title: "Background",
                    choices: IslandBackground.allCases.map { (id: $0.rawValue, title: $0.title) },
                    selection: $background
                )
                note("Glass is clear Liquid Glass and follows the Liquid Glass slider in System Settings, Appearance. Frost is frosted glass. Dark frost is frosted glass over a dark fill.")

                HStack {
                    LaunchAtLoginToggle()
                    Spacer(minLength: 0)
                }
            }

            section("Try it") {
                HStack {
                    ActionButton(title: "Test notification") { app.testNotification() }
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
                note("macOS keeps every delivered notification in a store that only an app with Full Disk Access can read. In Privacy & Security, click Full Disk Access and add Imperator Island with the + button. If macOS asks, choose Bypass System Protections. macOS may quit the app: open it again.", size: 11)
                HStack(spacing: 8) {
                    ActionButton(title: "Open Privacy & Security") { app.openFullDiskAccess() }
                    ActionButton(title: "Check again") { app.checkAccessAgain() }
                }
            }

            section("Native banners") {
                note("To keep the island as the only place a notification appears, open Notifications in System Settings, pick each app, and switch off Desktop. Leave Allow notifications and Notification Center on: with them off macOS never delivers the notification, so nothing is left for the island to read.", size: 11)
                HStack {
                    ActionButton(title: "Open Notifications settings") { app.openNotificationSettings() }
                    Spacer(minLength: 0)
                }
            }

            // Last, always.
            section("Updates") {
                UpdateRows()
            }
        }
        .padding(20)
        .frame(width: Self.width, alignment: .leading)
    }

    /// A line of quiet explanation under a setting.
    private func note(_ text: String, size: CGFloat = 10) -> some View {
        Text(text)
            .font(.system(size: size))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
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
