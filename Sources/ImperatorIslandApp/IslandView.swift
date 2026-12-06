import AppKit
import IslandCore
import Observation
import SwiftUI

/// Chrome only: black capsule, clipping, tap target. Its height is driven by the
/// panel, which is sized from `IslandContent`.
struct IslandView: View {
    let model: IslandModel
    @State private var measuredHeight: CGFloat = 0
    /// One namespace for the whole island, so the container can carry the shape from
    /// pill to list instead of cross fading two unrelated surfaces.
    @Namespace private var glassNamespace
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
    private var island: some View {
        GlassEffectContainer(spacing: IslandGlass.containerSpacing) {
            IslandContent(model: model)
                .frame(width: model.contentWidth, alignment: .top)
                .glassEffectID("island", in: glassNamespace)
                // The pill is one piece of glass. The list is not: every row is its own
                // capsule, so the container behind them stays empty and the list reads as
                // a stack of islands instead of a panel with text in it.
                .modifier(IslandGlassChrome(shape: shape, enabled: !expanded))
                .clipShape(shape, enabled: !expanded)
                .onGeometryChange(for: CGFloat.self) { proxy in
                    (proxy.size.height * 2).rounded() / 2
                } action: { height in
                    // Half point steps: the window is snapped to this value, and a
                    // radius that follows a fraction of a point only re-enters layout
                    // for nothing.
                    if measuredHeight != height { measuredHeight = height }
                    model.onContentHeight?(height)
                }
                // Entry, exit and hover scale the whole island from the top centre in
                // one layer transform, owned by the hosting view. Doing it here scaled
                // the content inside a glass that kept its size.
                // One layer for the whole island. The entry and exit scale is a layer
                // transform on the hosting view, and the glass effect is composited by
                // the system: without flattening it here the glass kept its size while
                // the window vanished, which read as the island blinking out.
                .compositingGroup()
                .animation(shapeAnimation, value: expanded)
                .animation(reduceMotion ? IslandMotion.reduceMotion : IslandMotion.widthChange, value: model.contentWidth)
                .animation(reduceMotion ? IslandMotion.reduceMotion : IslandMotion.hover, value: model.isPointerInside)
        }
    }

    /// Capsule for the pill, rounded rectangle for the list, with the radius clamped to
    /// half the height so a short list never gets a corner it cannot hold.
    private var shape: AnyShape {
        guard expanded else { return AnyShape(Capsule(style: .continuous)) }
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
                        .foregroundStyle(Color.white.opacity(0.8))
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

    var body: some View {
        // The button sits over the bottom band of the list instead of under it. The
        // rows keep room below the last one, so nothing readable ends up behind it and
        // the island does not grow a footer's worth of height.
        ZStack(alignment: .top) {
            rows

            if model.rows.isEmpty {
                Text("No notifications")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.white.opacity(0.65))
                    .padding(.top, 14)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }

            // Nothing to clear, nothing to press: an empty list carries no button.
            if !model.rows.isEmpty {
            VStack {
                Spacer(minLength: 0)
                ClearAllButton(state: model.clearState) {
                    // The rows leave one by one and the island collapses once the last of
                    // them is gone: the completion criteria waits for the animation to be
                    // logically finished, not merely to have started.
                    withAnimation(
                        (reduceMotion ? IslandMotion.reduceMotion : IslandMotion.rowOut),
                        completionCriteria: .logicallyComplete
                    ) {
                        model.requestClearAll()
                    } completion: {
                        // The island closes on its own once the last row is gone.
                    }
                }
                .frame(maxWidth: 160)
                .padding(.bottom, 6)
            }
            }
        }
        .frame(height: model.listHeight)
        .padding(.horizontal, 12)
        .padding(.top, 2)
        .padding(.bottom, 12)
    }

    /// A band at each end that fades to clear. It is bound to the viewport, so rows slide
    /// under it and dissolve instead of being cut. The bottom band is tall enough to
    /// cover the button, which floats over it.
    private var edgeFade: some View {
        VStack(spacing: 0) {
            LinearGradient(
                colors: [Color.black.opacity(0), Color.black],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: IslandLayout.listTopFadeHeight)
            Rectangle().fill(Color.black)
            LinearGradient(
                colors: [Color.black, Color.black.opacity(0)],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: IslandLayout.listFadeHeight)
            // Fully clear under the button: the fade has finished before the button's
            // own band starts, so no row can be read through it.
            Color.clear.frame(height: IslandLayout.clearAllBand)
        }
    }

    private var rows: some View {
        ScrollViewReader { proxy in
        ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: IslandLayout.rowSpacing) {
                    ForEach(Array(model.rows.enumerated()), id: \.element.id) { index, row in
                        let height = index < model.rowHeights.count
                            ? model.rowHeights[index]
                            : IslandLayout.queueRowHeight
                        QueueRow(item: row, detail: model.detailRowID == row.id, height: height) {
                            model.openRow(row)
                        }
                        .transition(
                            AnyTransition.asymmetric(
                                insertion: AnyTransition.move(edge: .top).combined(with: .opacity),
                                removal: AnyTransition.offset(y: -12).combined(with: .opacity)
                            )
                        )
                        .animation(
                            (reduceMotion ? IslandMotion.reduceMotion : IslandMotion.rowIn)
                                // Capped so the last row never starts so late that the
                                // list outlasts the 0.30 s morph.
                                .delay(Double(min(index, 5)) * IslandMotion.rowInStagger),
                            value: model.rows.count
                        )
                    }
                }
                .padding(.bottom, IslandLayout.listBottomInset)
                .frame(maxWidth: .infinity, alignment: .top)
                // Without this the scroll view cuts its content at the frame edge before
                // the mask runs, and the cut shows as a hard line in the fade band.
                .scrollClipDisabled()
        }
        .frame(height: model.listHeight)
        .mask(edgeFade)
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

/// The glass, and the material behind it on a system without glass. The tint is dark on
/// purpose: white text on clear glass over a bright photo is the one case the contrast
/// check fails, and a dark tint is what keeps the text above 4.5:1 there.
enum IslandGlass {
    static let containerSpacing: CGFloat = 10

    @available(macOS 26.0, *)
    static var effect: Glass {
        .regular.tint(Color.black.opacity(IslandGlassTint.opacity)).interactive()
    }
}

private struct IslandGlassChrome: ViewModifier {
    let shape: AnyShape
    /// False in the list, where the rows carry their own capsules and the space
    /// between them must stay empty.
    let enabled: Bool

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            if enabled {
                content
                    .background(shape.fill(Color.black.opacity(IslandGlassTint.scrimOpacity)))
                    .glassEffect(IslandGlass.effect, in: shape)
            } else {
                content
            }
        } else {
            if enabled {
                content
                    .background(.ultraThinMaterial, in: shape)
                    .overlay(shape.stroke(Color.white.opacity(0.12), lineWidth: 1))
            } else {
                content
            }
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
    /// Opened by a swipe down: the title keeps one line and the body wraps under it.
    let detail: Bool
    let height: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 8) {
                AppGlyph(bundleIdentifier: item.notification.bundleIdentifier, size: 16)
                if detail {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: title)
                            .font(.system(size: 12, weight: .semibold))
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Text(verbatim: item.notification.body)
                            .font(.system(size: 11))
                            .lineLimit(4)
                            .truncationMode(.tail)
                    }
                    .foregroundStyle(Color.white)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Text(verbatim: line)
                        .font(.system(size: 11))
                        .foregroundStyle(Color.white)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: height)
            .background(
                Capsule(style: .continuous)
                    .fill(Color.black.opacity(0.55))
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
            )
            .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: line))
    }

    private var title: String {
        item.notification.title.isEmpty ? item.appName : item.notification.title
    }

    /// One line per row: the title carries the identity and the summary follows it,
    /// cut with an ellipsis rather than wrapped, so no row is taller than its
    /// neighbour.
    private var line: String {
        let title = item.notification.title.isEmpty ? item.appName : item.notification.title
        let summary = item.notification.summary
        return summary.isEmpty ? title : "\(title) - \(summary)"
    }
}

/// The warning both Clear all buttons carry, so the menu and the list cannot drift apart.
enum ClearAllCopy {
    static let warning = "Clears every notification in Notification Center. This cannot be undone."
}

/// The one button on glass. `.glass` is the system's own glass button style; the
/// capsule is the fallback on a system without it. It clears the whole notification
/// centre, so its tooltip says so, and a failed step says so in the button instead of
/// looking like success.
private struct ClearAllButton: View {
    let state: IslandModel.ClearState
    let action: () -> Void

    private var title: String {
        switch state {
        case .idle: return "Clear all"
        case .clearing: return "Clearing..."
        case .failed: return "Clear failed"
        }
    }

    private var warning: String {
        if case .failed(let reason) = state { return reason }
        return ClearAllCopy.warning
    }

    var body: some View {
        // A plain capsule rather than `.glass`: over the transparent list the system
        // glass button drew grey on grey and read as disabled, which it was not.
        CapsuleButton(title: title, kind: .secondary, action: action)
            .opacity(state == .clearing ? 0.55 : 1)
            .disabled(state == .clearing)
            .help(warning)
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
        case .secondary: return Color.white.opacity(0.34)
        }
    }

    private var foreground: Color {
        switch kind {
        case .primary: return Color.black
        case .secondary: return Color.white
        }
    }
}
