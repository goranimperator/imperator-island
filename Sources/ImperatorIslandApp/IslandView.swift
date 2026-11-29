import AppKit
import IslandCore
import Observation
import SwiftUI

/// Chrome only: black capsule, clipping, tap target. Its height is driven by the
/// panel, which is sized from `IslandContent`.
struct IslandView: View {
    let model: IslandModel
    @State private var measuredHeight: CGFloat = 0

    private var expanded: Bool { model.phase == .expanded }

    private var radius: CGFloat {
        let target = expanded ? IslandMetrics.cornerExpanded : IslandMetrics.cornerCollapsed
        return max(0, min(target, measuredHeight / 2))
    }

    var body: some View {
        ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(Color.black)
                .overlay(
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
                )
            IslandContent(model: model)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onGeometryChange(for: CGFloat.self) { proxy in
            (proxy.size.height * 2).rounded() / 2
        } action: { height in
            // Half point steps: during a spring the window changes every frame, and
            // writing the height each time re-enters SwiftUI's layout for a radius
            // that moved by a fraction of a point.
            if measuredHeight != height { measuredHeight = height }
        }
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .scaleEffect(model.presentScale, anchor: .top)
        .animation(IslandMotion.animation, value: expanded)
    }
}

/// The app icon at the size the pill and the preview both use.
struct AppGlyph: View {
    let bundleIdentifier: String
    let size: CGFloat

    var body: some View {
        Image(nsImage: AppIcons.image(for: bundleIdentifier))
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
    }
}

/// The whole collapsed pill, padding included, as one view. The panel width is
/// measured from exactly this view offscreen, so the capsule can never end up
/// narrower than its own contents and clip the right edge.
///
/// The sending app's icon on the left, then as much of the text as the width allows.
/// Nothing here is fixed to its ideal width: the panel decides the width, capped at
/// `IslandLayout.collapsedMaxWidth`, and each line ends in an ellipsis when it runs out
/// of room. A fixed size pill would draw past the capsule instead and get clipped
/// mid letter.
struct CollapsedPill: View {
    let item: IslandModel.Item

    var body: some View {
        HStack(spacing: 8) {
            AppGlyph(bundleIdentifier: item.notification.bundleIdentifier, size: 18)
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: NotificationText.clippedTitle(headerTitle))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if !summary.isEmpty {
                    Text(verbatim: NotificationText.summary(summary))
                        .font(.system(size: 11))
                        .foregroundStyle(Color.white.opacity(0.62))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
    }

    private var headerTitle: String {
        let title = item.notification.title
        return title.isEmpty ? item.appName : title
    }

    private var summary: String {
        item.notification.summary
    }
}

/// The actual text and controls, with intrinsic height and no greedy frame, so an
/// offscreen hosting view can measure exactly how tall the island needs to be.
struct IslandContent: View {
    let model: IslandModel

    private var item: IslandModel.Item? { model.item }
    private var expanded: Bool { model.phase == .expanded }

    var body: some View {
        Group {
            if let item {
                if expanded {
                    preview(for: item)
                } else {
                    // The tap lives on the pill and not on the whole island: a
                    // gesture on an ancestor competes with the preview's buttons.
                    CollapsedPill(item: item)
                        .contentShape(Rectangle())
                        .onTapGesture { model.open() }
                }
            } else {
                Color.clear.frame(height: 0)
            }
        }
        .padding(.horizontal, expanded ? 16 : 0)
        .frame(maxWidth: expanded ? .infinity : nil, alignment: .top)
    }

    private func preview(for item: IslandModel.Item) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            header(for: item)
            Divider().overlay(Color.white.opacity(0.12))
            text(for: item)
            actions(for: item)
        }
        .padding(.top, 10)
        .padding(.bottom, 12)
    }

    private func header(for item: IslandModel.Item) -> some View {
        HStack(spacing: 8) {
            AppGlyph(bundleIdentifier: item.notification.bundleIdentifier, size: 16)
            Text(verbatim: item.appName)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.75))
                .lineLimit(1)
            Spacer(minLength: 0)
            Text(verbatim: Self.time(item.notification.deliveredAt))
                .font(.system(size: 10).monospacedDigit())
                .foregroundStyle(Color.white.opacity(0.4))
        }
    }

    /// The title and the body, capped exactly where a macOS banner caps them: two
    /// lines of title and four of body. Text taller than the cap scrolls instead of
    /// being thrown away.
    private func text(for item: IslandModel.Item) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            if !item.notification.title.isEmpty {
                Text(verbatim: item.notification.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .lineLimit(NotificationText.previewTitleLineLimit)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !item.notification.subtitle.isEmpty {
                Text(verbatim: item.notification.subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(Color.white.opacity(0.7))
                    .lineLimit(1)
            }
            if !item.notification.body.isEmpty {
                bodyText(item.notification.body)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Short bodies are cut at the four lines a banner draws. A body taller than the
    /// preview cap is given a scroll view and no line limit: capping it and then
    /// scrolling would show an empty box under four lines with nothing to reach.
    @ViewBuilder
    private func bodyText(_ body: String) -> some View {
        let width = max(0, model.contentWidth - 32)
        let needed = IslandLayout.detailTextHeight(body, width: width)
        if needed > IslandLayout.detailCapHeight {
            ScrollView(.vertical, showsIndicators: true) {
                bodyLabel(body, lineLimit: nil)
            }
            .frame(height: IslandLayout.detailCapHeight)
        } else {
            bodyLabel(body, lineLimit: NotificationText.previewBodyLineLimit)
        }
    }

    private func bodyLabel(_ body: String, lineLimit: Int?) -> some View {
        Text(verbatim: body)
            .font(.system(size: 11))
            .foregroundStyle(Color.white.opacity(0.7))
            .lineLimit(lineLimit)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func actions(for item: IslandModel.Item) -> some View {
        HStack(spacing: 6) {
            CapsuleButton(title: "Open app", kind: .primary) {
                model.open()
            }
            CapsuleButton(title: "Dismiss", kind: .secondary) {
                model.dismiss()
            }
        }
    }

    private static func time(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }
}

private struct CapsuleButton: View {
    enum Kind { case primary, secondary }

    let title: String
    let kind: Kind
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(verbatim: title)
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(background, in: Capsule(style: .continuous))
                .foregroundStyle(foreground)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: title))
    }

    private var background: Color {
        switch kind {
        case .primary: return Color.white
        case .secondary: return Color.white.opacity(0.14)
        }
    }

    private var foreground: Color {
        switch kind {
        case .primary: return Color.black
        case .secondary: return Color.white
        }
    }
}
