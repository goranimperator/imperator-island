import IslandCore
import SwiftUI

/// The rows of "Send to iPhone": the switch, what to send, when, which apps, and a test.
/// Off, and no app chosen, until the user says so.
struct ForwardRows: View {
    private let forwarder = Forwarder.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            toggleRow(
                "Send to my iPhone",
                isOn: Binding(get: { forwarder.settings.isEnabled }, set: { forwarder.settings.isEnabled = $0 })
            )
            note("Sends the notifications of the apps you choose to your own iPhone, as an iMessage to your Apple Account. Nothing goes through anyone else. Needs iMessage on this Mac and the same Apple Account on the iPhone.")
                .padding(.bottom, 10)
            if forwarder.settings.isEnabled {
                divider
                contentRow
                divider
                toggleRow(
                    "Only when I am away",
                    isOn: Binding(get: { forwarder.settings.onlyWhenAway }, set: { forwarder.settings.onlyWhenAway = $0 })
                )
                note("Away is a locked or sleeping Mac, or two minutes without a key or the mouse. Off also sends while you work.")
                    .padding(.bottom, 10)
                divider
                appsRow
                divider
                testRow
            }
        }
    }

    private var contentRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("What to send")
                .font(.system(size: 13))
            SegmentRow {
                ForEach(ForwardContent.allCases) { choice in
                    SegmentButton(label: choice.title, selected: forwarder.settings.content == choice) {
                        forwarder.settings.content = choice
                    }
                }
            }
            note(forwarder.settings.content.note)
        }
        .padding(.vertical, 10)
    }

    private var appsRow: some View {
        let apps = forwarder.seenApps.sorted { $0.value.localizedCaseInsensitiveCompare($1.value) == .orderedAscending }
        return VStack(alignment: .leading, spacing: 8) {
            Text("Apps")
                .font(.system(size: 13))
            if apps.isEmpty {
                note("No app has sent a notification since this app started. An app shows up here when it does.")
            } else {
                note("Only the apps you switch on are sent.")
                ForEach(apps, id: \.key) { bundleIdentifier, name in
                    HStack(spacing: 8) {
                        AppGlyph(bundleIdentifier: bundleIdentifier, size: 18)
                        Text(verbatim: name)
                            .font(.system(size: 13))
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        Toggle("", isOn: Binding(
                            get: { forwarder.settings.isChosen(bundleIdentifier) },
                            set: { forwarder.settings.set(bundleIdentifier, chosen: $0) }
                        ))
                        .toggleStyle(.switch)
                        .scaleEffect(0.55, anchor: .trailing)
                        .tint(AppColors.brand)
                        .labelsHidden()
                        .accessibilityLabel(Text(verbatim: name))
                    }
                    .frame(height: 22)
                }
            }
        }
        .padding(.vertical, 10)
    }

    private var testRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("Try it")
                    .font(.system(size: 13))
                Spacer(minLength: 0)
                ActionButton(title: "Send a test message") { forwarder.sendTest() }
            }
            switch forwarder.status {
            case .idle:
                EmptyView()
            case .sent(let date):
                note("Sent \(date.formatted(date: .omitted, time: .standard)). Look at your iPhone.")
            case .failed(let reason):
                Text(verbatim: reason)
                    .font(.system(size: 11))
                    .foregroundStyle(AppColors.error)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 10)
    }

    private func toggleRow(_ title: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 13))
            Spacer()
            Toggle("", isOn: isOn)
                .toggleStyle(.switch)
                .scaleEffect(0.55, anchor: .trailing)
                .tint(AppColors.brand)
                .labelsHidden()
                .accessibilityLabel(Text(title))
        }
        .frame(height: 16)
        .padding(.vertical, 10)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var divider: some View {
        Divider().opacity(0.5)
    }
}
