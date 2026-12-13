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
                    // Asks first. The list closes and the menu opens with the question,
                    // and the rows go only once the answer is yes.
                    model.requestClearAll()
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
            // No fade at the top: the first row is the one the user came for, and the
            // backdrop behind it is what fades, not the row.
            Rectangle().fill(Color.black)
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
                    // Measured once per pass: the open row is measured from its text, and
                    // asking per row measured it once for every row in the list.
                    let heights = model.rowHeights
                    ForEach(Array(model.rows.enumerated()), id: \.element.id) { index, row in
                        let height = index < heights.count ? heights[index] : IslandLayout.queueRowHeight
                        QueueRow(item: row, detail: model.detailRowID == row.id, height: height) {
                            model.openRow(row)
                        }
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
        // The system's own Liquid Glass, untinted: the surface macOS draws for its own
        // banners. The rows in the list use the same call, so a single pill and a list of
        // them read as one family.
        if enabled {
            content
                .glassEffect(.regular, in: shape)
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
            // The system's own Liquid Glass, untinted, like the pill and the banners macOS draws.
            .glassEffect(.regular, in: Capsule(style: .continuous))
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

/// The one button in the list: glass tinted with the brand red, so it reads as a button
/// and not as another row. Plain button style and a glass effect that is not interactive,
/// because the system's glass button styles bring a hover and press effect with them.
private struct CapsuleButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(verbatim: title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.white)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .glassEffect(.regular.tint(AppColors.brand.opacity(0.85)), in: Capsule(style: .continuous))
                .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: title))
    }
}


/// The blurred ground behind the list. The material is the system's own, so Reduce
/// Transparency turns it into a flat fill without any code here. Two masks multiply: one
/// fades the left and right edges, one fades the bottom, and the top stays full.
struct ListBackdrop: View {
    var veil = true

    var body: some View {
        // The fades are capped by the size, so a short empty list keeps a solid middle
        // instead of being faded away entirely.
        GeometryReader { proxy in
            let side = min(IslandLayout.backdropSideFade, proxy.size.width / 4)
            let bottom = min(IslandLayout.backdropBottomFade, proxy.size.height * 0.45)
            let top = min(IslandLayout.backdropTopFade, proxy.size.height * 0.2)
            BackdropSurface(side: side, bottom: bottom, top: top, veil: veil)
                .mask {
                    // A feathered rounded rectangle, so the veil falls away the way the
                    // stacked blur does: softly, and rounder than a box.
                    RoundedRectangle(cornerRadius: IslandLayout.backdropCorner, style: .continuous)
                        .fill(Color.black)
                        .padding(.horizontal, side)
                        .padding(.top, top)
                        .padding(.bottom, bottom)
                        .blur(radius: max(side, bottom) / 2.2)
                }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}


/// A blur of whatever is behind the window. SwiftUI's materials only blur what is drawn
/// inside the same window, and this window is transparent, so they show nothing here.
///
/// The blur is composited by the window server. A SwiftUI mask, a layer mask and a
/// gradient `maskImage` all leave it with a hard edge at the window's border, so the fade
/// is built out of the blur itself: a stack of blur layers, each one a little further
/// in from the left, right and bottom edges and each partly transparent. Where the layers
/// overlap the blur is full strength, and at the very edge only the outermost one is left.
struct BehindWindowBlur: NSViewRepresentable {
    var side: CGFloat = 0
    var bottom: CGFloat = 0
    var top: CGFloat = 0

    func makeNSView(context: Context) -> SteppedBlurView {
        let view = SteppedBlurView()
        view.side = side
        view.bottom = bottom
        view.top = top
        return view
    }

    func updateNSView(_ view: SteppedBlurView, context: Context) {
        guard view.side != side || view.bottom != bottom || view.top != top else { return }
        view.side = side
        view.bottom = bottom
        view.top = top
        view.needsLayout = true
    }
}

final class SteppedBlurView: NSView {
    var side: CGFloat = 0
    var bottom: CGFloat = 0
    var top: CGFloat = 0

    /// Layers in the stack. Each adds `layerAlpha` of blur, so the inner area reaches
    /// 1 - 0.5^6, which is 98 percent. Few layers on purpose: every one is a blur the
    /// window server has to compute.
    private static let steps = 6
    private static let layerAlpha: CGFloat = 0.5
    private var layers: [NSVisualEffectView] = []

    override init(frame: NSRect) {
        super.init(frame: frame)
        for _ in 0..<Self.steps {
            let blur = NSVisualEffectView()
            blur.blendingMode = .behindWindow
            blur.material = .hudWindow
            blur.state = .active
            blur.appearance = NSAppearance(named: .darkAqua)
            blur.alphaValue = Self.layerAlpha
            blur.wantsLayer = true
            blur.layer?.masksToBounds = true
            addSubview(blur)
            layers.append(blur)
        }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func layout() {
        super.layout()
        let w = bounds.width, h = bounds.height
        let sideStep = min(side, w / 2) / CGFloat(Self.steps)
        let bottomStep = min(bottom, h) / CGFloat(Self.steps)
        let topStep = min(top, h) / CGFloat(Self.steps)
        for (index, blur) in layers.enumerated() {
            let i = CGFloat(index)
            let x = sideStep * i
            let y = bottomStep * i
            let t = topStep * i
            // Not flipped: y grows upwards, so the bottom inset is the origin.
            let frame = NSRect(x: x, y: y, width: max(0, w - 2 * x), height: max(0, h - y - t))
            blur.frame = frame
            blur.layer?.cornerRadius = min(IslandLayout.backdropCorner, frame.width / 2, frame.height / 2)
        }
    }
}


/// The list's ground: the blur with a dark veil over it, so the backdrop reads as a
/// surface and not as a smear. The veil is what sets how opaque the blur feels.
struct BackdropSurface: View {
    var side: CGFloat = 0
    var bottom: CGFloat = 0
    var top: CGFloat = 0
    var veil = true

    var body: some View {
        ZStack {
            BehindWindowBlur(side: side, bottom: bottom, top: top)
            if veil { Color.black.opacity(IslandLayout.backdropVeil) }
        }
    }
}


/// The one blurred ground behind the open list, from the bottom of the menu bar down past
/// the last row, fading out on all four sides. It lives in its own window because a blur
/// can only cover the window it is in, and it stops short of the bar because the bar cuts
/// it off hard.
struct TopBlurStrip: View {
    var veil = true

    var body: some View {
        ListBackdrop(veil: veil)
    }
}
