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

/// The age on screen and the one VoiceOver says are read again every half minute, so a list
/// left open does not keep a stale one. Counted from the delivery, so "1m ago" comes on time.
private extension TimelineSchedule where Self == PeriodicTimelineSchedule {
    static func age(of item: IslandModel.Item) -> PeriodicTimelineSchedule {
        .periodic(from: item.notification.deliveredAt, by: 30)
    }
}

/// The headline of a banner or a row, with its age at the right.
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
            TimelineView(.age(of: item)) { context in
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
extension IslandModel.Item {
    func spokenLabel(now: Date) -> String {
        [appName, headline == appName ? "" : headline, detail, RelativeAge.label(from: notification.deliveredAt, now: now)]
            .filter { !$0.isEmpty }
            .joined(separator: ", ")
    }
}

private extension View {
    /// One element for VoiceOver, whatever is inside it.
    func spoken(as item: IslandModel.Item) -> some View {
        TimelineView(.age(of: item)) { context in
            accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: item.spokenLabel(now: context.date)))
        }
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
                    .spoken(as: item)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { model.open() }
                    .accessibilityAction(named: Text("Show the list")) { model.expand() }
                    // Last: `spoken` wraps the banner, and a transition inside it is not seen.
                    .transition(.identity)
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
        // One read per pass: `rows` builds an array.
        let entries = model.rows
        let layout = model.listLayout
        // The button floats over the bottom of the list. The rows reach under it but are
        // invisible there: each one has faded to opacity 0 before the band starts.
        ZStack(alignment: .top) {
            rows(entries: entries, layout: layout)

            if entries.isEmpty {
                EmptyListIsland(failure: model.clearFailure, problem: model.storeProblem) {
                    model.onRequestSettings?()
                }
                .padding(.top, IslandMetrics.topMargin)
            }
            // Nothing to clear, nothing to press: an empty list carries no button, unless the
            // last clear failed and can be tried again.
            if !entries.isEmpty || model.clearFailure != nil {
                VStack {
                    Spacer(minLength: 0)
                    ClearAllButton(state: model.clearState, listIsEmpty: entries.isEmpty) {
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
        // The list gets shorter when a row goes, and Clear all rides its bottom edge: it
        // glides up with the rows instead of jumping.
        .animation(motion, value: entries.count)
        .padding(.horizontal, IslandLayout.listPadding)
        .padding(.bottom, IslandLayout.listBottomPadding)
        .onAppear {
            withAnimation(motion) { unfolded = true }
        }
    }

    private func rows(entries: [IslandModel.Item], layout: (height: CGFloat, scrolls: Bool)) -> some View {
        ScrollView(.vertical, showsIndicators: false) {
            // Not a LazyVStack: it draws no rows at all when many go at once from a list that
            // is scrolled to its end. `EdgeFadeRow` builds the rows as they come near instead.
            VStack(spacing: IslandLayout.rowSpacing) {
                ForEach(entries, id: \.id) { row in
                    QueueRow(item: row, model: model)
                        .modifier(EdgeFadeRow(
                            buttonTop: model.clearAllTop,
                            scrolls: layout.scrolls
                        ))
                        .modifier(UnfoldRow(folded: row.id != entries.first?.id && !unfolded))
                        .modifier(SpokenRow(item: row, model: model))
                        .transition(
                            reduceMotion ? AnyTransition.opacity : AnyTransition.asymmetric(
                                insertion: AnyTransition.move(edge: .top).combined(with: .opacity),
                                removal: AnyTransition.modifier(
                                    active: CollapseToTop(collapsed: true),
                                    identity: CollapseToTop(collapsed: false)
                                )
                            )
                        )
                }
            }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { model.rowsFrame = $0 }
            // No stagger: every row starts and ends inside the same 0.30 s, so the list
            // never outlasts the morph.
            .animation(motion, value: entries.count)
            .padding(.top, IslandMetrics.topMargin)
            .frame(maxWidth: .infinity, alignment: .top)
        }
        // A margin and not padding: a row that VoiceOver asks for then stops above Clear all,
        // where it is whole.
        .contentMargins(.bottom, entries.isEmpty ? 0 : buttonBand, for: .scrollContent)
        .frame(height: layout.height + IslandMetrics.topMargin)
        .coordinateSpace(name: EdgeFadeRow.space)
    }
}

/// An empty list is still an island: one piece of glass, the size of a row. It says why it
/// is empty, since no notifications, no access and a clear that failed are three things.
private struct EmptyListIsland: View {
    let failure: String?
    let problem: String?
    let openSettings: () -> Void

    var body: some View {
        if let failure {
            island("Clear failed", failure)
        } else if let problem {
            Button(action: openSettings) { island(problem, "Click to open Settings") }
                .buttonStyle(.plain)
        } else {
            island("No notifications", nil)
        }
    }

    private func island(_ headline: String, _ detail: String?) -> some View {
        VStack(spacing: IslandLayout.rowLineSpacing) {
            Text(verbatim: headline)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.white.opacity(detail == nil ? 0.8 : 1))
                .lineLimit(1)
            if let detail {
                Text(verbatim: detail).bannerDetailStyle(lineLimit: 1)
            }
        }
        .padding(.horizontal, IslandLayout.rowHorizontalPadding)
        .frame(maxWidth: .infinity)
        .frame(height: IslandLayout.queueRowHeight)
        .modifier(BannerGlass(radius: IslandLayout.rowCorner))
        .contentShape(RoundedRectangle(cornerRadius: IslandLayout.rowCorner, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// A row that is cleared shrinks into its own top edge while it fades, and the rows under it
/// glide up into the space it leaves.
private struct CollapseToTop: ViewModifier {
    let collapsed: Bool

    func body(content: Content) -> some View {
        content
            .scaleEffect(x: 1, y: collapsed ? 0.001 : 1, anchor: .top)
            .opacity(collapsed ? 0 : 1)
    }
}

/// The rows behind the first start folded under it, a little up and clear, and unfold
/// once the list has appeared. The first row is the banner that was on screen, so it never
/// moves: that is what makes the list read as the banner opening.
private struct UnfoldRow: ViewModifier {
    let folded: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(folded ? 0 : 1)
            .offset(y: folded && !reduceMotion ? -IslandLayout.queueRowHeight / 2 : 0)
    }
}

/// Fades a row to nothing before it reaches Clear all (BrandBook section 24.4: glass ignores
/// a mask, so the row's own opacity does it). A row is whole while its bottom is more than
/// the gap above the button, and at opacity 0 once its bottom reaches the button's top. With
/// the list at its full height the chosen number of rows are whole at the top of the scroll
/// and at the bottom of it. At the top the list is cut by the menu bar's edge.
private struct EdgeFadeRow: ViewModifier {
    nonisolated static let space = "listViewport"

    /// Where the button's top edge is, measured from the top of the list.
    let buttonTop: CGFloat
    /// A list that fits has nothing to fade: every row stays whole above the button.
    let scrolls: Bool

    /// An empty place of the row's size until the row first comes near: the glass of twenty
    /// rows at once drops frames when the list opens.
    @State private var isBuilt = false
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
        let maxY = position.minY + IslandLayout.queueRowHeight
        let raw = max(0, min(1, (buttonTop - maxY) / max(1, fadeLength)))
        return (raw * 50).rounded() / 50
    }

    private func refresh() {
        let next = updatedOpacity()
        if next != opacity { opacity = next }
        let viewHeight = buttonTop + IslandLayout.clearAllBand
        if !isBuilt, IslandLayout.isReached(rowTop: position.minY, viewHeight: viewHeight) { isBuilt = true }
    }

    func body(content: Content) -> some View {
        ZStack { if isBuilt { content } }
            .frame(maxWidth: .infinity)
            .frame(height: IslandLayout.queueRowHeight)
            .opacity(opacity)
            // A row that has faded out must not take clicks.
            .allowsHitTesting(opacity > 0.05)
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.frame(in: .named(Self.space)).minY
            } action: { minY in
                position.minY = minY
                refresh()
            }
            // The list can start to scroll without the row having moved.
            .onChange(of: buttonTop) { refresh() }
            .onChange(of: scrolls) { refresh() }
    }
}

/// A row as VoiceOver meets it: an element of its own behind the row. The row itself is none
/// while it is faded out or not built yet, and VoiceOver would stop at the last row in view.
private struct SpokenRow: ViewModifier {
    let item: IslandModel.Item
    let model: IslandModel

    func body(content: Content) -> some View {
        content.background {
            Color.clear
                .spoken(as: item)
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { model.pressRow(item) }
                .accessibilityAction(named: "Clear") { model.swipeAway(item.id) }
                // As wide as an open row is, or it would cover the row's Clear.
                .padding(.trailing, max(0, model.swipeState(for: item.id).reveal))
        }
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

/// A list row is always a headline and one line of text.
///
/// Swiped left, the row gets narrower from the right while its content slides left inside
/// it, the corner radius stays, and a Clear pill grows beside it. Let go half way and the
/// pill stays open; pull across the row and it clears. A swipe right closes it again.
private struct QueueRow: View {
    let item: IslandModel.Item
    let model: IslandModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Where the last mouse drag had got to, so each step is the difference.
    @State private var lastDragX: CGFloat = 0

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: IslandLayout.rowCorner, style: .continuous)
    }

    var body: some View {
        let state = model.swipeState(for: item.id)
        GeometryReader { proxy in
            let full = proxy.size.width
            let reveal = min(max(state.reveal, 0), full)
            ZStack(alignment: .leading) {
                face(full: full, reveal: reveal)
                if state.needsPill {
                    ClearPill(width: max(0, reveal - IslandLayout.rowSwipeGap), grows: state.isClearing) {
                        model.swipeAway(item.id)
                    }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
            .frame(width: full, height: IslandLayout.queueRowHeight, alignment: .leading)
        }
        .frame(height: IslandLayout.queueRowHeight)
        .animation(state.isDragging ? nil : IslandMotion.swipe(reduceMotion: reduceMotion), value: state.reveal)
        // First in line, or a drag that ends on the row or on Clear would be a click there too.
        .highPriorityGesture(mouseSwipe(state: state))
    }

    /// The row as it narrows: laid out at its full width and moved left by the reveal, inside
    /// a frame that is only as wide as what is left, cut to the same rounded shape.
    private func face(full: CGFloat, reveal: CGFloat) -> some View {
        Button(action: { model.pressRow(item) }) {
            RowFace(item: item)
                .frame(width: full, height: IslandLayout.queueRowHeight, alignment: .leading)
                .offset(x: -reveal)
                // A plain button takes clicks only where its label draws, so not beside the words.
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(width: max(0, full - reveal), height: IslandLayout.queueRowHeight, alignment: .leading)
        .clipShape(shape)
        .modifier(BannerGlass(radius: IslandLayout.rowCorner))
        .contentShape(shape)
        // `SpokenRow` is the element.
        .accessibilityHidden(true)
    }

    /// The same swipe with a mouse: a sideways drag on the row.
    private func mouseSwipe(state: RowSwipeState) -> some Gesture {
        DragGesture(minimumDistance: 10)
            .onChanged { value in
                if !state.isDragging {
                    guard abs(value.translation.width) > abs(value.translation.height) else { return }
                    model.swipeBegan(item.id)
                    lastDragX = 0
                }
                model.swipeMoved(item.id, by: -(value.translation.width - lastDragX), at: value.time.timeIntervalSinceReferenceDate)
                lastDragX = value.translation.width
            }
            .onEnded { _ in
                guard state.isDragging else { return }
                model.swipeEnded(item.id)
            }
    }
}

/// What stands in a row. A view of its own, so a swipe that narrows the row does not build it
/// again on every step.
private struct RowFace: View {
    let item: IslandModel.Item

    var body: some View {
        HStack(spacing: IslandLayout.rowGap) {
            AppGlyph(bundleIdentifier: item.notification.bundleIdentifier, size: IslandLayout.rowIconSize)
            VStack(alignment: .leading, spacing: IslandLayout.rowLineSpacing) {
                BannerHeadline(item: item, fontSize: 12.5)
                if !item.detail.isEmpty {
                    Text(verbatim: item.detail)
                        .bannerDetailStyle(lineLimit: 1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, IslandLayout.rowHorizontalPadding)
    }
}

/// The pill a swipe brings out beside a row. Its own piece of glass, as wide as the swipe
/// has made room for.
private struct ClearPill: View {
    let width: CGFloat
    /// It starts with no width when it comes with a row already on its way out, as when
    /// VoiceOver clears one. A swipe draws it out itself.
    let grows: Bool
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hasAppeared = false

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: IslandLayout.rowCorner, style: .continuous)
    }

    var body: some View {
        let width = grows && !hasAppeared ? 0 : width
        Button(action: action) {
            Text("Clear")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Color.white)
                .lineLimit(1)
                .fixedSize()
                .opacity(min(1, width / 56))
                .frame(width: width, height: IslandLayout.queueRowHeight)
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .frame(width: width, height: IslandLayout.queueRowHeight)
        .clipShape(shape)
        .modifier(BannerGlass(radius: IslandLayout.rowCorner))
        .opacity(width > 1 ? 1 : 0)
        .allowsHitTesting(width > 24)
        .accessibilityHidden(width < 8)
        .onAppear {
            withAnimation(IslandMotion.swipe(reduceMotion: reduceMotion)) { hasAppeared = true }
        }
    }
}

/// The glass of a banner or a row, in the background chosen in Settings (BrandBook section
/// 24.3): Glass is `.clear` tinted by the system's Liquid Glass slider and Frost is
/// `.regular`. Dark glass and Dark frost are `.clear` and `.regular` over a dark fill drawn by
/// SwiftUI inside the shape. A thin lit rim goes on top of all four, brighter at the top, so
/// the edge reads as light catching glass.
struct BannerGlass: ViewModifier {
    let radius: CGFloat
    @AppStorage(IslandBackground.storageKey) private var storedBackground = IslandBackground.default.rawValue
    /// The system's Liquid Glass slider, read live from the global domain.
    @AppStorage("NSGlassTintAmount") private var systemGlassAmount: Double = 0

    private var background: IslandBackground { .resolve(storedBackground) }

    /// The lit rim: built once, not for every row on every pass.
    private static let rim = LinearGradient(
        colors: [Color.white.opacity(0.38), Color.white.opacity(0.06), Color.white.opacity(0.16)],
        startPoint: .top,
        endPoint: .bottom
    )

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let glass: Glass = switch background {
        case .glass: .clear.tint(Color.black.opacity(IslandBackground.glassTint(systemAmount: systemGlassAmount)))
        case .darkGlass: .clear
        case .frost, .darkFrost: .regular
        }
        content
            .background { shape.fill(Color.black.opacity(background.fillOpacity)) }
            .glassEffect(glass, in: shape)
            .overlay {
                shape.strokeBorder(Self.rim, lineWidth: 0.75)
                .allowsHitTesting(false)
            }
    }
}

/// What Clear all does, for its tooltip.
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
    /// The empty list says itself what went wrong, so the button only says what it does.
    let listIsEmpty: Bool
    let action: () -> Void

    var body: some View {
        CapsuleButton(title: listIsEmpty && state != .clearing ? "Try again" : state.buttonTitle, action: action)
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
