import AppKit
import IslandCore
import Observation
import SwiftUI

/// Chrome only: the glass, clipping and the tap target. Its height is driven by the
/// panel, which is sized from `IslandContent`.
struct IslandView: View {
    let model: IslandModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The motion from the table, or a plain fade when the system asks for less.
    private var motion: Animation { IslandMotion.animation(reduceMotion: reduceMotion) }

    private var expanded: Bool { model.phase == .expanded }

    /// The island draws at its own size and sits at the top of the window, instead of
    /// stretching to fill it. That is what lets the panel hold room for both states
    /// during a morph: the glass is always exactly the content, and the window around it
    /// may be larger without the island growing with it.
    var body: some View {
        VStack(spacing: 0) {
            island
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    /// The single banner is one piece of glass in a glass container. The list's rows sit
    /// outside it, and outside the flattening group: inside them the system ignored a
    /// row's opacity, and the rows could not fade at the bottom of the list.
    @ViewBuilder
    private var island: some View {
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
            .modifier(IslandGlassChrome(enabled: !expanded))
            .clipShape(RoundedRectangle(cornerRadius: IslandLayout.bannerCorner, style: .continuous), enabled: !expanded)
            .onGeometryChange(for: CGFloat.self) { proxy in
                (proxy.size.height * 2).rounded() / 2
            } action: { height in
                model.onContentHeight?(height)
            }
            .animation(motion, value: expanded)
            .animation(motion, value: model.contentWidth)
            // A banner of one line and one of three differ in height. Without this the
            // new text and its padding land in one frame while the width glides, and the
            // banner visibly jumps.
            .animation(motion, value: model.item?.id)
    }
}

/// The app icon at the size the banner and the list rows both use.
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

/// How a banner or a row speaks the sender's text.
private extension View {
    /// The text under a headline: smaller and softer than it, cut with an ellipsis.
    func bannerDetailStyle(lineLimit: Int) -> some View {
        font(.system(size: 12))
            .foregroundStyle(Color.white.opacity(0.78))
            .lineLimit(lineLimit)
            .truncationMode(.tail)
    }
}

/// The headline of a banner or a row, with its age at the right. The age is read again
/// every half minute, so a list left open does not keep a stale one.
private struct BannerHeadline: View {
    let item: IslandModel.Item
    let fontSize: CGFloat

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(verbatim: item.headline)
                .font(.system(size: fontSize, weight: .semibold))
                .foregroundStyle(Color.white)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 4)
            TimelineView(.periodic(from: .now, by: 30)) { context in
                Text(verbatim: RelativeAge.label(from: item.notification.deliveredAt, now: context.date))
                    .font(.system(size: 11))
                    .foregroundStyle(Color.white.opacity(0.6))
                    .lineLimit(1)
                    .fixedSize()
            }
        }
    }
}

/// What VoiceOver says for a banner or a row: who sent it, the headline, the text and how
/// old it is, in one phrase.
private extension IslandModel.Item {
    func spokenLabel(text: String) -> String {
        [appName, headline == appName ? "" : headline, text, RelativeAge.label(from: notification.deliveredAt)]
            .filter { !$0.isEmpty }
            .joined(separator: ", ")
    }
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
        .padding(.vertical, IslandLayout.rowVerticalPadding)
    }
}

/// The text of a banner: a bold headline with the age at the right, then the subtitle and
/// body as one run of at most two lines. Two lines are always used when there is text to
/// fill them, and one when there is not.
struct BannerText: View {
    let item: IslandModel.Item

    var body: some View {
        VStack(alignment: .leading, spacing: IslandLayout.rowLineSpacing) {
            BannerHeadline(item: item, fontSize: 13)
            if !item.detail.isEmpty {
                Text(verbatim: item.detail)
                    .bannerDetailStyle(lineLimit: 2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// The actual text and controls, with intrinsic height and no greedy frame, so an
/// offscreen hosting view can measure exactly how tall the banner needs to be.
struct IslandContent: View {
    let model: IslandModel

    var body: some View {
        Group {
            if model.phase == .expanded {
                // The list opens even when it has nothing to show, so the gesture always
                // gets an answer. The swap from the banner is instant: the first row sits
                // exactly where the banner was, and the rows behind it unfold from there.
                QueueList(model: model)
                    .transition(.identity)
            } else if let item = model.item {
                // Clicks on the banner are handled in the hosting view, not by a
                // SwiftUI gesture: SwiftUI can coalesce the two clicks of a double
                // click into one tap, and then the list never opens.
                CollapsedPill(item: item)
                    .transition(.identity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: item.spokenLabel(text: item.detail)))
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { model.open() }
                    .accessibilityAction(named: Text("Show the list")) { model.expand() }
            } else {
                Color.clear.frame(height: 0)
            }
        }
    }
}

/// The queue. Each row is a banner of its own, one line of text under the headline, and
/// all of them are as wide as the banner. Rows fade out before they reach Clear all,
/// which floats over the bottom of the list.
struct QueueList: View {
    let model: IslandModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// False until the list has appeared. The rows behind the first one start folded
    /// under it and unfold from there.
    @State private var unfolded = false

    /// The band at the bottom that belongs to Clear all: the gap above it, the button and
    /// the air under it. Rows have faded to nothing by the top of this band, and the last
    /// row comes to rest just above it when the list is scrolled to the end.
    private var buttonBand: CGFloat { IslandLayout.clearAllBand + IslandLayout.clearAllGap }

    private var motion: Animation { IslandMotion.animation(reduceMotion: reduceMotion) }

    var body: some View {
        // One read of the rows and of their layout per pass: each of them builds arrays
        // and measures the open row.
        let entries = model.rows
        let layout = model.listLayout
        // The button floats over the bottom of the list. The rows reach under it but are
        // invisible there: each one has faded to opacity 0 before the band starts.
        ZStack(alignment: .top) {
            rows(entries: entries, layout: layout)

            if entries.isEmpty {
                // One glass island, the size of a row, so an empty list is still an island.
                Text("No notifications")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.8))
                    .frame(maxWidth: .infinity)
                    .frame(height: IslandLayout.queueRowHeight)
                    .modifier(BannerGlass(radius: IslandLayout.rowCorner))
                    .padding(.top, IslandMetrics.topMargin)
            } else {
                // Nothing to clear, nothing to press: an empty list carries no button.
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
        .frame(height: layout.height + IslandMetrics.topMargin)
        .padding(.horizontal, IslandLayout.listPadding)
        .padding(.bottom, IslandLayout.listBottomPadding)
        .onAppear {
            withAnimation(motion) { unfolded = true }
        }
    }

    private func rows(entries: [IslandModel.Item], layout: (heights: [CGFloat], height: CGFloat, scrolls: Bool)) -> some View {
        let buttonTop = layout.height + IslandMetrics.topMargin - IslandLayout.clearAllBand
        return ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: IslandLayout.rowSpacing) {
                    ForEach(Array(entries.enumerated()), id: \.element.id) { index, row in
                        let height = index < layout.heights.count ? layout.heights[index] : IslandLayout.queueRowHeight
                        QueueRow(item: row, detail: model.detailRowID == row.id, height: height) {
                            model.openRow(row)
                        }
                        .modifier(EdgeFadeRow(
                            id: row.id,
                            buttonTop: buttonTop,
                            rowHeight: height,
                            scrolls: layout.scrolls,
                            onFrame: { id, frame in model.rowFrames[id] = frame }
                        ))
                        .modifier(UnfoldRow(folded: index > 0 && !unfolded))
                        .transition(
                            AnyTransition.asymmetric(
                                insertion: AnyTransition.move(edge: .top).combined(with: .opacity),
                                removal: AnyTransition.offset(y: -12).combined(with: .opacity)
                            )
                        )
                    }
                }
                // No stagger: every row starts and ends inside the same 0.30 s, so the list
                // never outlasts the morph.
                .animation(motion, value: entries.count)
                .padding(.top, IslandMetrics.topMargin)
                .padding(.bottom, entries.isEmpty ? 0 : buttonBand)
                .frame(maxWidth: .infinity, alignment: .top)
            }
            .frame(height: layout.height + IslandMetrics.topMargin)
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
                    withAnimation(motion) {
                        proxy.scrollTo(id, anchor: .center)
                    }
                }
            }
        }
    }
}

/// The rows behind the first start folded under it, a little up and clear, and unfold
/// once the list has appeared. The first row is the banner that was on screen, so it never
/// moves: that is what makes the list read as the banner opening.
private struct UnfoldRow: ViewModifier {
    let folded: Bool

    func body(content: Content) -> some View {
        content
            .opacity(folded ? 0 : 1)
            .offset(y: folded ? -IslandLayout.queueRowHeight / 2 : 0)
    }
}

/// Keeps a row's frame where the controller can read it, and fades the row to nothing
/// before it reaches Clear all. Liquid Glass is composited by the window server and ignores
/// a SwiftUI mask, so a mask over the rows faded their text and left the glass cut at the
/// edge. Opacity is applied to the row itself, which takes the glass with it. A row is
/// whole while its bottom is more than the gap above the button, and at opacity 0 once its
/// bottom reaches the button's top, so no row is ever visible behind the button. With the
/// list at its full height the chosen number of rows are whole at the top of the scroll and
/// at the bottom of it. At the top the list is cut by the menu bar's edge.
private struct EdgeFadeRow: ViewModifier {
    nonisolated static let space = "listViewport"

    let id: Int64
    /// Where the button's top edge is, measured from the top of the list.
    let buttonTop: CGFloat
    let rowHeight: CGFloat
    /// A list that fits has nothing to fade: every row stays whole above the button.
    let scrolls: Bool
    /// Told where the row is on every move, and with nil when it leaves.
    let onFrame: (Int64, CGRect?) -> Void

    /// The latest top edge, in a box nobody observes: it changes on every scroll frame, and
    /// only a change of the opacity below is worth a redraw.
    private final class Position {
        var minY: CGFloat = 0
    }

    @State private var position = Position()
    /// In steps of a fiftieth, so a row at rest, whole or gone, is not redrawn while the
    /// others scroll past.
    @State private var opacity: Double = 1

    private func updatedOpacity() -> Double {
        guard scrolls else { return 1 }
        let fadeLength = IslandLayout.clearAllGap
        let maxY = position.minY + rowHeight
        let raw = max(0, min(1, (buttonTop - maxY) / max(1, fadeLength)))
        return (raw * 50).rounded() / 50
    }

    private func refresh() {
        let next = updatedOpacity()
        if next != opacity { opacity = next }
    }

    func body(content: Content) -> some View {
        content
            .opacity(opacity)
            // A row that has faded out must not take clicks.
            .allowsHitTesting(opacity > 0.05)
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .named(Self.space))
            } action: { frame in
                position.minY = frame.minY
                onFrame(id, frame)
                refresh()
            }
            // The list can start to scroll, or the row change height, without the row
            // having moved.
            .onChange(of: buttonTop) { refresh() }
            .onChange(of: rowHeight) { refresh() }
            .onChange(of: scrolls) { refresh() }
            .onDisappear { onFrame(id, nil) }
    }
}

/// Shared glass constants.
enum IslandGlass {
    static let containerSpacing: CGFloat = 10
}

private struct IslandGlassChrome: ViewModifier {
    /// False in the list, where every row carries its own glass and the space between
    /// them must stay empty.
    let enabled: Bool

    func body(content: Content) -> some View {
        // The banner is one piece of glass, the same as a row, so a single banner and a
        // list of them read as one family.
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
    /// Opened by a swipe down: the headline keeps one line and the text wraps under it.
    let detail: Bool
    let height: CGFloat
    let action: () -> Void

    /// What is drawn under the headline: the opened row's text, or one line of the detail.
    private var text: String { detail ? item.notification.lines.openText : item.detail }

    var body: some View {
        Button(action: action) {
            HStack(alignment: detail ? .top : .center, spacing: IslandLayout.rowGap) {
                AppGlyph(bundleIdentifier: item.notification.bundleIdentifier, size: IslandLayout.rowIconSize)
                    .padding(.top, detail ? IslandLayout.rowVerticalPadding : 0)
                VStack(alignment: .leading, spacing: IslandLayout.rowLineSpacing) {
                    BannerHeadline(item: item, fontSize: 12.5)
                    if !text.isEmpty {
                        Text(verbatim: text)
                            .bannerDetailStyle(lineLimit: detail ? NotificationText.previewBodyLineLimit : 1)
                    }
                }
                .fixedSize(horizontal: false, vertical: detail)
                .padding(.top, detail ? IslandLayout.rowVerticalPadding : 0)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, IslandLayout.rowHorizontalPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: height)
            .modifier(BannerGlass(radius: IslandLayout.rowCorner))
            .contentShape(RoundedRectangle(cornerRadius: IslandLayout.rowCorner, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: item.spokenLabel(text: text)))
    }
}

/// The glass of a banner or a row, in the background the user chose in Settings: Glass is
/// `.clear` tinted as far as the system's Liquid Glass slider says, Frost is `.regular`,
/// which always frosts, and Dark frost is Frost over a dark fill. A thin lit rim goes on
/// top of all three, the way an iPhone banner has one: a gradient, brighter at the top, so
/// the edge reads as light catching glass and not as an outline.
///
/// The tint is a glass tint for Glass only. The dark fill is drawn by SwiftUI inside the
/// shape, because a glass tint is painted over the whole window rectangle by the window
/// server, outside the rounded shape.
struct BannerGlass: ViewModifier {
    let radius: CGFloat
    @AppStorage(IslandBackground.storageKey) private var storedBackground = IslandBackground.default.rawValue
    /// The system's Liquid Glass slider, read live from the global domain.
    @AppStorage("NSGlassTintAmount") private var systemGlassAmount: Double = 0

    private var background: IslandBackground { .resolve(storedBackground) }

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let glass: Glass = background == .glass
            ? .clear.tint(Color.black.opacity(IslandBackground.glassTint(systemAmount: systemGlassAmount)))
            : .regular
        content
            .background { shape.fill(Color.black.opacity(background.fillOpacity)) }
            .glassEffect(glass, in: shape)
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

/// The one button in the list. It clears the whole notification centre, so its tooltip says
/// so, and a failed step says so in the button instead of looking like success.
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

/// The button: the same Liquid Glass as the rows and the same 12 pt padding around its
/// text above and below, twice that at the sides, and only as wide as its words. Not tinted
/// red, at rest or pressed. A glass effect that is not interactive, and the plain button
/// style, because the system's glass button styles bring a hover and press effect.
private struct CapsuleButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(verbatim: title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.white)
                .lineLimit(1)
                .padding(.horizontal, 2 * IslandLayout.bannerPadding)
                .padding(.vertical, IslandLayout.bannerPadding)
                .modifier(BannerGlass(radius: IslandLayout.clearAllButtonHeight / 2))
                .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: title))
    }
}
