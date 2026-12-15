import SwiftUI

/// A row of buttons where one is selected, in the brand red. It stands in for a segmented
/// picker, which draws its selection in the system accent colour and not in Imperator red.
/// The same control Imperator Dock Folders uses in its settings.
struct ChoiceButtons<ID: Hashable>: View {
    let title: String
    let choices: [(id: ID, title: String)]
    @Binding var selection: ID

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 13))
            HStack(spacing: 6) {
                ForEach(choices, id: \.id) { choice in
                    let selected = selection == choice.id
                    Button {
                        selection = choice.id
                    } label: {
                        Text(choice.title)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(selected ? Color.white : Color.primary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(selected ? AppColors.brand : Color.white.opacity(0.08))
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
    }
}
