import NotifyCore
import SwiftUI

/// One icon slot for a category: a lucide glyph where the category has one, the SF
/// Symbol otherwise. Both paths are tinted by the category colour.
struct CategoryGlyph: View {
    let category: EventCategory
    let size: CGFloat

    var body: some View {
        if let image = CategoryIcon.image(for: category, size: size) {
            Image(nsImage: image)
                .renderingMode(.template)
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
                .foregroundStyle(IslandPalette.color(for: category))
        } else {
            Image(systemName: category.symbolName)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(IslandPalette.color(for: category))
        }
    }
}
