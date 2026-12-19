import IslandCore
import SwiftUI

/// Background: the four looks of the island, two to a row. The Settings window and the
/// menu bar panel both show this one, so the two cannot drift apart.
struct BackgroundChoices: View {
    @AppStorage(IslandBackground.storageKey) private var background = IslandBackground.default.rawValue

    private static let rows: [[IslandBackground]] = stride(from: 0, to: IslandBackground.allCases.count, by: 2).map {
        Array(IslandBackground.allCases[$0..<min($0 + 2, IslandBackground.allCases.count)])
    }

    var body: some View {
        // The look the island draws: a stored value that is not one of the choices means
        // the default, so the default is the one shown as chosen.
        let current = IslandBackground.resolve(background)
        VStack(spacing: 6) {
            ForEach(Array(Self.rows.enumerated()), id: \.offset) { _, row in
                SegmentRow {
                    ForEach(row) { look in
                        SegmentButton(label: look.title, selected: current == look) {
                            background = look.rawValue
                        }
                    }
                }
            }
        }
    }
}

/// Keep on screen in seconds: how long a banner stays before the island collapses.
struct SecondsChoices: View {
    private let settings = AppSettings.shared

    var body: some View {
        SegmentRow {
            ForEach(Array(AppSettings.allowedSeconds), id: \.self) { seconds in
                SegmentButton(label: "\(seconds)", selected: settings.displaySeconds == seconds) {
                    settings.displaySeconds = seconds
                }
            }
        }
    }
}

/// Max notifications in list: how many pills show before the list scrolls.
struct VisibleRowsChoices: View {
    private let settings = AppSettings.shared

    var body: some View {
        SegmentRow {
            ForEach(IslandLayout.visibleRowChoices, id: \.self) { rows in
                SegmentButton(label: "\(rows)", selected: settings.visibleRows == rows) {
                    settings.visibleRows = rows
                }
            }
        }
    }
}
