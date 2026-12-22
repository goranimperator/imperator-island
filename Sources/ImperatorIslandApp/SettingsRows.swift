import SwiftUI

/// A row in the Settings window with a 13pt name and a switch at its trailing edge
/// (brandbook 6.4 and 7.2). What a click does, and when the value is read, is up to its user.
struct SwitchRow: View {
    let title: String
    let isOn: Binding<Bool>

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 13))
            Spacer()
            Toggle(title, isOn: isOn)
                .toggleStyle(.switch)
                .scaleEffect(0.55, anchor: .trailing)
                .tint(AppColors.brand)
                .labelsHidden()
        }
        // The switch keeps a 24pt layout height; the row is held to 16pt (7.2).
        .frame(height: 16)
        .padding(.vertical, 10)
    }
}

/// The line between two rows in a Settings card.
struct RowDivider: View {
    var body: some View {
        Divider().opacity(0.5)
    }
}
