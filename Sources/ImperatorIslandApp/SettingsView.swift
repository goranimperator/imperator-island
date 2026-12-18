import IslandCore
import Observation
import SwiftUI

struct SettingsView: View {
    /// The window is as wide as this, and as tall as the form, so no scrollbar shows.
    static let width: CGFloat = 420
    /// Only on a screen too short for the whole form does the page scroll.
    private static var maxHeight: CGFloat {
        (NSScreen.main?.visibleFrame.height ?? 900) - 80
    }

    let app: AppDelegate
    @Bindable private var settings = AppSettings.shared
    @AppStorage(IslandBackground.storageKey) private var background = IslandBackground.default.rawValue
    @State private var contentHeight: CGFloat = 0
    private let accessibility = AccessibilityAccess.shared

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
                note("Seconds before the banner collapses. An open list stays open.")

                ChoiceButtons(
                    title: "Max pills",
                    choices: IslandLayout.visibleRowChoices.map { (id: $0, title: "\($0)") },
                    selection: $settings.visibleRows
                )
                note("Pills shown at once. With more, the list scrolls.")

                ChoiceButtons(
                    title: "Background",
                    choices: IslandBackground.allCases.map { (id: $0.rawValue, title: $0.title) },
                    selection: $background
                )
                note("Glass follows the Liquid Glass setting in Appearance. Dark frost adds a dark fill.")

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
                accessState(app.state.sentence, isOn: app.state.isReady)
                if !app.state.isReady {
                    note("Reading notifications needs Full Disk Access. Add Imperator Island with + there. If macOS quits the app, open it again.", size: 11)
                    HStack(spacing: 8) {
                        ActionButton(title: "Open Privacy & Security") { app.openFullDiskAccess() }
                        ActionButton(title: "Check again") { app.checkAccessAgain() }
                    }
                }

                accessState(accessibility.isAllowed ? "Accessibility is on" : "Accessibility is off", isOn: accessibility.isAllowed)
                if !accessibility.isAllowed {
                    note("Lets a click open the exact chat. Without it, a click opens the app.", size: 11)
                    ActionButton(title: "Open Accessibility") { accessibility.request() }
                }
            }

            section("Native banners") {
                note("Turn on Do Not Disturb to stop the macOS banners. The island still shows every notification. For one app, switch off Desktop in its Notifications settings. Keep Allow notifications and Notification Center on, or the island gets nothing.", size: 11)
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

    private func accessState(_ sentence: String, isOn: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: isOn ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(isOn ? AppColors.success : AppColors.error)
            Text(verbatim: sentence)
                .font(.system(size: 12, weight: .medium))
            Spacer(minLength: 0)
        }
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
