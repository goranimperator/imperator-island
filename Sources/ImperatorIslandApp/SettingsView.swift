import SwiftUI

struct SettingsView: View {
    /// The window is as wide as this, and as tall as the form, so no scrollbar shows.
    static let width: CGFloat = 420
    /// Only on a screen too short for the whole form does the page scroll.
    private static var maxHeight: CGFloat {
        ScreenGeometry.maxWindowHeight(on: NSScreen.main)
    }

    let app: AppDelegate
    @State private var contentHeight: CGFloat = 0
    private let accessibility = AccessibilityAccess.shared

    /// One page, no tabs: titled sections, each one rounded card of rows, as in Imperator
    /// FinderTerminal. Which apps reach the island is decided in System Settings, under
    /// Notifications, so a switch for each app here only repeated that setting and could
    /// disagree with it.
    var body: some View {
        ScrollView {
            form
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
        }
        .scrollDisabled(contentHeight <= Self.maxHeight)
        .frame(width: Self.width, height: contentHeight > 0 ? min(contentHeight, Self.maxHeight) : nil)
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 22) {
            section("Display") {
                choiceRow("Background", note: "\"Glass\" follows the Liquid Glass setting in Appearance. The dark choices add a dark fill.") {
                    BackgroundChoices()
                }
                rowDivider
                choiceRow("Keep on screen in seconds", note: "Seconds before the banner collapses. An open list stays open.") {
                    SecondsChoices()
                }
                rowDivider
                choiceRow("Max notifications in list", note: "Pills shown at once. With more, the list scrolls.") {
                    VisibleRowsChoices()
                }
            }

            section("Send to iPhone") {
                ForwardRows()
            }
            section("General") {
                LoginItemRow()
            }

            section("Setup") {
                tryItRow
                rowDivider
                accessRow
                rowDivider
                nativeBannersRow
            }

            // Last, always.
            section("Updates") {
                UpdateRows()
            }
        }
        .padding(20)
        .frame(width: Self.width, alignment: .leading)
    }

    // MARK: Rows

    private var tryItRow: some View {
        HStack(spacing: 8) {
            Text("Try it")
                .font(.system(size: 13))
            Spacer(minLength: 0)
            ActionButton(title: "Test notification") { app.testNotification() }
        }
        .padding(.vertical, 10)
    }

    private var accessRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Access")
                .font(.system(size: 13))
            accessState(app.state.sentence, isOn: app.state.isReady)
            if !app.state.isReady {
                note("Reading notifications needs Full Disk Access. Add Imperator Island with + there. If macOS quits the app, open it again.")
                HStack(spacing: 8) {
                    ActionButton(title: "Open Privacy & Security") { app.openFullDiskAccess() }
                    ActionButton(title: "Check again") { app.checkAccessAgain() }
                }
            }
            accessState(accessibility.isAllowed ? "Accessibility is on" : "Accessibility is off", isOn: accessibility.isAllowed)
            if !accessibility.isAllowed {
                note("Lets a click open the exact chat. Without it, a click opens the app.")
                ActionButton(title: "Open Accessibility") { accessibility.request() }
            }
        }
        .padding(.vertical, 10)
    }

    private var nativeBannersRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Native banners")
                .font(.system(size: 13))
            note("Turn on Do Not Disturb to stop the macOS banners. The island still shows every notification. For one app, switch off Desktop in its Notifications settings. Keep Allow notifications and Notification Center on, or the island gets nothing.")
            ActionButton(title: "Open Notifications settings") { app.openNotificationSettings() }
        }
        .padding(.vertical, 10)
    }

    /// A row's 13pt name above its choice buttons (brandbook 7.20), with a note under them.
    private func choiceRow<Buttons: View>(_ title: String, note text: String, @ViewBuilder buttons: () -> Buttons) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 13))
            buttons()
            note(text)
        }
        .padding(.vertical, 10)
    }

    private func accessState(_ sentence: String, isOn: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: isOn ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(isOn ? AppColors.success : AppColors.error)
            Text(verbatim: sentence)
                .font(.system(size: 13))
            Spacer(minLength: 0)
        }
    }

    /// A line of quiet explanation under a setting: brandbook 3.2's status text, 11pt.
    private func note(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Sections

    private var rowDivider: some View {
        Divider().opacity(0.5)
    }

    /// A 13pt semibold title above one rounded card of rows.
    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
            VStack(alignment: .leading, spacing: 0) {
                content()
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.06)))
        }
    }
}
