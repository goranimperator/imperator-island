import IslandCore
import SwiftUI

/// Keep on screen, Max notifications and Background. Settings shows all three with a note
/// under each; the menu bar panel shows only Background, without the note, so it is one
/// click away.
struct DisplayChoices: View {
    var showsNotes = true
    var backgroundOnly = false

    @Bindable private var settings = AppSettings.shared
    @AppStorage(IslandBackground.storageKey) private var background = IslandBackground.default.rawValue

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !backgroundOnly {
                ChoiceButtons(
                    title: "Keep on screen in seconds",
                    choices: AppSettings.allowedSeconds.map { (id: $0, title: "\($0)") },
                    selection: $settings.displaySeconds
                )
                note("Seconds before the banner collapses. An open list stays open.")

                ChoiceButtons(
                    title: "Max notifications in list",
                    choices: IslandLayout.visibleRowChoices.map { (id: $0, title: "\($0)") },
                    selection: $settings.visibleRows
                )
                note("Pills shown at once. With more, the list scrolls.")
            }

            ChoiceButtons(
                title: "Background",
                choices: IslandBackground.allCases.map { (id: $0.rawValue, title: $0.title) },
                selection: $background,
                columns: 2
            )
            note("\"Glass\" follows the Liquid Glass setting in Appearance. The dark choices add a dark fill.")
        }
    }

    @ViewBuilder
    private func note(_ text: String) -> some View {
        if showsNotes {
            Text(text)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
