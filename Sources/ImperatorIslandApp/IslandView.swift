import AppKit
import IslandCore
import Observation
import SwiftUI

/// Chrome only: the glass, clipping and the tap target. Its height is driven by the
/// panel, which is sized from `IslandContent`.
struct IslandView: View {
    let model: IslandModel
    @State private var measuredHeight: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The motion from the table, or a plain fade when the system asks for less.
    private var shapeAnimation: Animation {
        reduceMotion ? IslandMotion.reduceMotion : IslandMotion.animation
    }

    private var expanded: Bool { model.phase == .expanded }


    /// The island draws at its own size and sits at the top of the window, instead of
    /// stretching to fill it. That is what lets the panel hold room for both states
    /// during a morph: the glass is always exactly the content, and the window around it
    /// may be larger without the capsule growing with it.
    var body: some View {
        VStack(spacing: 0) {
            island
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    /// The glass is the chrome now: no black fill behind it. The container is what lets
    /// the form grow from capsule to rounded rectangle as one piece of glass.
    @ViewBuilder
    private var island: some View {
        // The list's rows are separate glass layers, so they sit outside the glass container
        // and the flattening group: inside them the system ignored a row's opacity, and the
        // rows could not fade at the edges of the list.
        if expanded {
            islandBody
        } else {
            GlassEffectContainer(spacing: IslandGlass.containerSpacing) {
                islandBody
                    .compositingGroup()
            }
        }
    }

    private var islandBody: some View {
        IslandContent(model: model)
            .frame(width: model.contentWidth, alignment: .top)
            .modifier(IslandGlassChrome(shape: shape, enabled: !expanded))
            .clipShape(shape, enabled: !expanded)
            .onGeometryChange(for: CGFloat.self) { proxy in
                (proxy.size.height * 2).rounded() / 2
            } action: { height in
                if measuredHeight != height { measuredHeight = height }
                model.onContentHeight?(height)
            }
            .animation(shapeAnimation, value: expanded)
            .animation(reduceMotion ? IslandMotion.reduceMotion : IslandMotion.widthChange, value: model.contentWidth)
            .animation(reduceMotion ? IslandMotion.reduceMotion : IslandMotion.widthChange, value: model.item?.id)
            .animation(reduceMotion ? IslandMotion.reduceMotion : IslandMotion.hover, value: model.isPointerInside)
    }

    /// Capsule for the pill, rounded rectangle for the list, with the radius clamped to
    /// half the height so a short list never gets a corner it cannot hold.
    private var shape: AnyShape {
        guard expanded else {
            return AnyShape(RoundedRectangle(cornerRadius: IslandLayout.bannerCorner, style: .continuous))
        }
        // The same radius the hit shape uses, so what is drawn and what takes clicks
        // are the same rectangle.
        let radius = max(0, min(IslandHitShape.listCornerRadius, measuredHeight / 2))
        return AnyShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

/// The app icon at the size the pill and the list both use.
struct AppGlyph: View {
    let bundleIdentifier: String
    let size: CGFloat

    var body: some View {
        Image(nsImage: AppIcons.image(for: bundleIdentifier))
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            // A macOS app icon sits in a 1024 grid with the art in the middle 824, so the
            // icon drawn at `size` shows art about 20 percent smaller, with a margin an
            // iPhone icon does not have. Scaled up to fill the box; the margin is clear.
            .scaleEffect(Self.artFill)
            // An icon that already fills its square would spill past the box once scaled,
            // so everything is cut to the usual icon outline.
            .clipShape(RoundedRectangle(cornerRadius: size * 0.225, style: .continuous))
    }

    private static let artFill: CGFloat = 1024.0 / 824.0
}

/// The whole collapsed banner, padding included, as one view. The panel height is
/// measured from exactly this view offscreen.
///
/// The sending app's icon on the left, then as much of the text as the width allows.
/// The width is `IslandLayout.bannerWidth`, and each line ends in an ellipsis when it
/// runs out of room.
struct CollapsedPill: View {
    let item: IslandModel.Item

    var body: some View {
        HStack(alignment: .center, spacing: IslandLayout.bannerGap) {
            AppGlyph(bundleIdentifier: item.notification.bundleIdentifier, size: IslandLayout.bannerIconSize)
            BannerText(item: item)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, IslandLayout.bannerPadding)
        .padding(.vertical, 12)
    }
}

/// The text of a banner: a bold headline with the age at the right, then the subtitle and
/// body as one run of at most two lines. Two lines are always used when there is text to
/// fill them, and one when there is not.
struct BannerText: View {
    let item: IslandModel.Item

    var body: some View {
        let lines = item.notification.lines
        let headline = lines.headline.isEmpty ? item.appName : lines.headline
        VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: NotificationText.clippedTitle(headline))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 4)
                // Re-read every half minute, so a list left open does not keep a stale age.
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    Text(verbatim: RelativeAge.label(from: item.notification.deliveredAt, now: context.date))
                        .font(.system(size: 11))
                        .foregroundStyle(Color.white.opacity(0.6))
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            if !lines.detail.isEmpty {
                Text(verbatim: lines.detail)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.white.opacity(0.78))
                    .lineLimit(2)
                    .truncationMode(.tail)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// The actual text and controls, with intrinsic height and no greedy frame, so an
/// offscreen hosting view can measure exactly how tall the island needs to be.
struct IslandContent: View {
    let model: IslandModel

    var body: some View {
        Group {
            if model.phase == .expanded {
                // The list opens even when it has nothing to show, so the gesture always
                // gets an answer.
                QueueList(model: model)
            } else if let item = model.item {
                // Clicks on the pill are handled in the hosting view, not by a
                // SwiftUI gesture: SwiftUI can coalesce the two clicks of a double
                // click into one tap, and then the list never opens.
                CollapsedPill(item: item)
            } else {
                Color.clear.frame(height: 0)
            }
        }
    }
}

/// The queue. Rows are one line each and exactly as wide as the list. Each row dims
/// itself over the last stretch before an edge, so no edge shows a cut capsule, and the
/// Clear all button floats over the bottom of the list.
struct QueueList: View {
    let model: IslandModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The band at the bottom that belongs to Clear all: the gap above it, the button and
    /// the air under it. Rows have faded to nothing by the top of this band, and the last
    /// row comes to rest just above it when the list is scrolled to the end.
    private var buttonBand: CGFloat { IslandLayout.clearAllBand + IslandLayout.clearAllGap }

    var body: some View {
        // The button floats over the bottom of the list. The rows reach under it but are
        // invisible there: each one has faded to opacity 0 before the band starts.
        ZStack(alignment: .top) {
            rows

            if model.rows.isEmpty {
                // One glass island, the size of a row, so an empty list is still an island.
                Text("No notifications")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.8))
                    .frame(maxWidth: .infinity)
                    .frame(height: IslandLayout.queueRowHeight)
                    .modifier(BannerGlass(radius: IslandLayout.rowCorner))
                    .padding(.top, IslandMetrics.topMargin)
            }

            // Nothing to clear, nothing to press: an empty list carries no button.
            if !model.rows.isEmpty {
                VStack {
                    Spacer(minLength: 0)
                    ClearAllButton(state: model.clearState) {
                        // No question first: the rows go at once.
                        model.requestClearAll()
                    }
                    .padding(.bottom, IslandLayout.clearAllBand - IslandLayout.clearAllButtonHeight)
                }
            }
        }
        // The list reaches up to the bottom edge of the menu bar and is cut there. The first
        // row starts `topMargin` below the bar through padding inside the scroll content.
        .frame(height: model.listHeight + IslandMetrics.topMargin)
        .padding(.horizontal, IslandLayout.listPadding)
        .padding(.bottom, 12)
    }

    private var rows: some View {
        ScrollViewReader { proxy in
        ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: IslandLayout.rowSpacing) {
                    // Measured once per pass: the open row is measured from its text, and
                    // asking per row measured it once for every row in the list.
                    let layout = model.listLayout
                    let heights = layout.heights
                    let buttonTop = layout.height + IslandMetrics.topMargin - IslandLayout.clearAllBand
                    let scrolls = layout.scrolls
                    ForEach(Array(model.rows.enumerated()), id: \.element.id) { index, row in
                        let height = index < heights.count ? heights[index] : IslandLayout.queueRowHeight
                        QueueRow(item: row, detail: model.detailRowID == row.id, height: height) {
                            model.openRow(row)
                        }
                        .modifier(EdgeFadeRow(
                            buttonTop: buttonTop,
                            rowHeight: height,
                            scrolls: scrolls
                        ))
                        .transition(
                            AnyTransition.asymmetric(
                                insertion: AnyTransition.move(edge: .top).combined(with: .opacity),
                                removal: AnyTransition.offset(y: -12).combined(with: .opacity)
                            )
                        )
                        // No stagger: every row starts and ends inside the same
                        // 0.30 s, so the list never outlasts the morph.
                        .animation(
                            reduceMotion ? IslandMotion.reduceMotion : IslandMotion.rowIn,
                            value: model.rows.count
                        )
                    }
                }
                .padding(.top, IslandMetrics.topMargin)
                .padding(.bottom, model.rows.isEmpty ? 0 : buttonBand)
                .frame(maxWidth: .infinity, alignment: .top)
        }
        .frame(height: model.listHeight + IslandMetrics.topMargin)
        .coordinateSpace(name: EdgeFadeRow.space)
        // The opened row is scrolled into view, so a swipe on a row near the fold shows
        // its text instead of leaving it below the edge.
        .onChange(of: model.detailRowID) { _, id in
            guard let id else { return }
            // The opened row may be below the fold, so the list scrolls to it. One run
            // loop turn first, because the row grows to its new height after this change
            // and scrolling to the old geometry would land short.
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(60))
                withAnimation(reduceMotion ? IslandMotion.reduceMotion : IslandMotion.rowIn) {
                    proxy.scrollTo(id, anchor: .center)
                }
            }
        }
        }
    }

}

/// Fades a row to nothing before it reaches Clear all. Liquid Glass is composited by the
/// window server and ignores a SwiftUI mask, so a mask over the rows faded their text and
/// left the glass cut at the edge. Opacity is applied to the row itself, which takes the
/// glass with it. A row is whole while its bottom is more than `fadeLength` above the
/// button, and at opacity 0 once its bottom reaches the button's top, so no row is ever
/// visible behind the button. The fade is as long as the gap above the button, so with
/// the list at its full height the chosen number of rows are whole at the top
/// of the scroll and at the bottom of it. At the top the list is cut by the menu bar's edge.
private struct EdgeFadeRow: ViewModifier {
    nonisolated static let space = "listViewport"
    /// Where the button's top edge is, measured from the top of the list.
    let buttonTop: CGFloat
    let rowHeight: CGFloat
    /// A list that fits has nothing to fade: every row stays whole above the button.
    let scrolls: Bool
    @State private var minY: CGFloat = 0

    private var opacity: Double {
        guard scrolls else { return 1 }
        let fadeLength = IslandLayout.clearAllGap
        let maxY = minY + rowHeight
        return Double(max(0, min(1, (buttonTop - maxY) / max(1, fadeLength))))
    }

    func body(content: Content) -> some View {
        content
            .opacity(opacity)
            // A row that has faded out must not take clicks.
            .allowsHitTesting(opacity > 0.05)
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .named(Self.space))
            } action: { frame in
                minY = frame.minY
            }
    }
}

/// Shared glass constants.
enum IslandGlass {
    static let containerSpacing: CGFloat = 10
}

private struct IslandGlassChrome: ViewModifier {
    let shape: AnyShape
    /// False in the list, where the rows carry their own capsules and the space
    /// between them must stay empty.
    let enabled: Bool

    func body(content: Content) -> some View {
        // The system's own Liquid Glass, untinted: the surface macOS draws for its own
        // banners. The rows in the list use the same call, so a single pill and a list of
        // them read as one family.
        if enabled {
            content
                .modifier(BannerGlass(radius: IslandLayout.bannerCorner))
        } else {
            content
        }
    }
}

private extension View {
    @ViewBuilder
    func clipShape<S: Shape>(_ shape: S, enabled: Bool) -> some View {
        if enabled { clipShape(shape) } else { self }
    }
}

private struct QueueRow: View {
    let item: IslandModel.Item
    /// Opened by a swipe down: the headline keeps one line and the body wraps under it.
    let detail: Bool
    let height: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: detail ? .top : .center, spacing: 10) {
                AppGlyph(bundleIdentifier: item.notification.bundleIdentifier, size: IslandLayout.rowIconSize)
                    .padding(.top, detail ? 12 : 0)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: NotificationText.clippedTitle(headline))
                        .font(.system(size: 12.5, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if detail {
                        Text(verbatim: item.notification.body.isEmpty ? item.notification.subtitle : item.notification.body)
                            .font(.system(size: 12))
                            .foregroundStyle(Color.white.opacity(0.78))
                            .lineLimit(NotificationText.previewBodyLineLimit)
                            .truncationMode(.tail)
                    } else if !oneLine.isEmpty {
                        Text(verbatim: oneLine)
                            .font(.system(size: 12))
                            .foregroundStyle(Color.white.opacity(0.78))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
                .foregroundStyle(Color.white)
                .fixedSize(horizontal: false, vertical: detail)
                .padding(.top, detail ? 12 : 0)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: height)
            .modifier(BannerGlass(radius: IslandLayout.rowCorner))
            .contentShape(RoundedRectangle(cornerRadius: IslandLayout.rowCorner, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: [headline, oneLine].filter { !$0.isEmpty }.joined(separator: ", ")))
    }

    private var headline: String {
        let lines = item.notification.lines
        return lines.headline.isEmpty ? item.appName : lines.headline
    }

    /// One line under the headline in the closed row, cut with an ellipsis.
    private var oneLine: String { item.notification.lines.detail }
}

/// The glass of a banner or a row: the system's Liquid Glass with a thin lit rim, the way
/// an iPhone banner has one. The rim is a gradient, brighter at the top, so the edge reads
/// as light catching glass and not as an outline.
struct BannerGlass: ViewModifier {
    let radius: CGFloat
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .glassEffect(.clear.tint(Color.black.opacity(0.15)), in: shape)
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.38), Color.white.opacity(0.06), Color.white.opacity(0.16)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.75
                )
                .allowsHitTesting(false)
            }
    }
}

/// The words both Clear all buttons carry, so the menu and the list cannot drift apart.
enum ClearAllCopy {
    static let warning = "Clears every notification in Notification Center. This cannot be undone."
}

extension IslandModel.ClearState {
    var buttonTitle: String {
        switch self {
        case .idle: return "Clear all"
        case .clearing: return "Clearing..."
        case .failed: return "Clear failed"
        }
    }

    /// The tooltip: the warning, or what went wrong after a failed clear.
    var helpText: String {
        if case .failed(let reason) = self { return reason }
        return ClearAllCopy.warning
    }
}

/// The one button on glass. `.glass` is the system's own glass button style; the
/// capsule is the fallback on a system without it. It clears the whole notification
/// centre, so its tooltip says so, and a failed step says so in the button instead of
/// looking like success.
private struct ClearAllButton: View {
    let state: IslandModel.ClearState
    let action: () -> Void

    var body: some View {
        CapsuleButton(title: state.buttonTitle, action: action)
            .opacity(state == .clearing ? 0.55 : 1)
            .disabled(state == .clearing)
            .help(state.helpText)
    }
}

/// The one button in the list: the same Liquid Glass as the rows and the same 12 pt padding
/// around its text, but only as wide as its words. Not tinted red, at rest or pressed. A
/// glass effect that is not interactive, and the plain button style, because the system's
/// glass button styles bring a hover and press effect.
private struct CapsuleButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(verbatim: title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.white)
                .lineLimit(1)
                // Twice the banner padding at the sides, the banner padding above and below.
                .padding(.horizontal, 2 * IslandLayout.bannerPadding)
                .padding(.vertical, IslandLayout.bannerPadding)
                .modifier(BannerGlass(radius: IslandLayout.clearAllButtonHeight / 2))
                .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: title))
    }
}


