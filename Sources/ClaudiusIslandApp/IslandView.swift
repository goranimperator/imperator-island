import SwiftUI
import NotifyCore

/// Chrome only: black capsule, clipping, tap target. Its height is driven by the
/// panel, which is sized from `IslandContent`.
struct IslandView: View {
    @ObservedObject var model: IslandModel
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
        .contentShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .onTapGesture {
            if !expanded { model.expand() }
        }
        .animation(IslandMotion.animation, value: expanded)
    }
}

/// The whole collapsed pill, padding included, as one view. The panel width is
/// measured from exactly this view offscreen, so the capsule can never end up
/// narrower than its own contents and clip the right edge.
struct CollapsedPill: View {
    let item: IslandModel.Item

    var body: some View {
        HStack(spacing: 8) {
            CategoryGlyph(category: item.stored.category, size: 13)
            Text(verbatim: item.stored.title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.white)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
            Spacer(minLength: 4)
            Text(verbatim: item.stored.projectName)
                .font(.system(size: 11))
                .foregroundStyle(Color.white.opacity(0.55))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }
}

/// The actual text and controls, with intrinsic height and no greedy frame, so an
/// offscreen hosting view can measure exactly how tall the island needs to be.
struct IslandContent: View {
    @ObservedObject var model: IslandModel

    private var item: IslandModel.Item? { model.item }
    private var expanded: Bool { model.phase == .expanded }

    var body: some View {
        Group {
            if let item {
                if expanded {
                    expandedBody(for: item)
                } else {
                    collapsedBody(for: item)
                }
            } else {
                Color.clear.frame(height: 0)
            }
        }
        .padding(.horizontal, expanded ? 16 : 0)
        .frame(maxWidth: .infinity, alignment: .top)
    }

    private func collapsedBody(for item: IslandModel.Item) -> some View {
        CollapsedPill(item: item)
    }

    private func expandedBody(for item: IslandModel.Item) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            header(for: item)
            Divider().overlay(Color.white.opacity(0.12))
            detail(for: item)
            actions(for: item)
        }
        // Top padding matches the pill's, and the title sits on the first line in
        // both states. Before, the expanded header put the category line above the
        // title, which dropped the title 15 pt on the click and read as the whole
        // island moving down while it opened.
        .padding(.top, 9)
        .padding(.bottom, 12)
    }

    private func header(for item: IslandModel.Item) -> some View {
        HStack(spacing: 8) {
            CategoryGlyph(category: item.stored.category, size: 13)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: item.stored.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .lineLimit(2)
                Text(verbatim: item.stored.category.displayName.uppercased())
                    .font(.system(size: 9, weight: .bold))
                    .tracking(0.6)
                    .foregroundStyle(Color.white.opacity(0.45))
            }
            Spacer(minLength: 0)
            Text(verbatim: item.stored.projectName)
                .font(.system(size: 10))
                .foregroundStyle(Color.white.opacity(0.45))
                .lineLimit(1)
        }
    }

    @ViewBuilder
    private func detail(for item: IslandModel.Item) -> some View {
        if !item.questions.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(item.questions) { question in
                    Text(verbatim: question.question)
                        .font(.system(size: 11))
                        .foregroundStyle(Color.white.opacity(0.75))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        } else if let toolInput = item.toolInput, !toolInput.isEmpty {
            detailText(toolInput, monospaced: true, opacity: 0.65)
        } else {
            detailText(item.stored.body, monospaced: false, opacity: 0.7)
        }
    }

    /// Short text is drawn whole with no reserved space. Text taller than the cap
    /// gets a scroll view of exactly the cap height, so the full command stays
    /// reachable without leaving empty space behind a short one.
    @ViewBuilder
    private func detailText(_ text: String, monospaced: Bool, opacity: Double) -> some View {
        let width = max(0, model.contentWidth - 32)
        let needed = IslandLayout.detailTextHeight(text, width: width, monospaced: monospaced)
        if needed > IslandLayout.detailCapHeight {
            ScrollView(.vertical, showsIndicators: true) {
                label(text, monospaced: monospaced, opacity: opacity)
            }
            .frame(height: IslandLayout.detailCapHeight)
        } else {
            label(text, monospaced: monospaced, opacity: opacity)
        }
    }

    private func label(_ text: String, monospaced: Bool, opacity: Double) -> some View {
        Text(verbatim: text)
            .font(monospaced ? .system(size: 10, design: .monospaced) : .system(size: 11))
            .foregroundStyle(Color.white.opacity(opacity))
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func actions(for item: IslandModel.Item) -> some View {
        if item.pendingRequestId == nil {
            CapsuleButton(title: "OK", kind: .secondary) {
                Task { @MainActor in model.dismiss() }
            }
        } else if !item.questions.isEmpty {
            VStack(spacing: 6) {
                ForEach(Array((choiceLabels(for: item) + [skipLabel]).chunked(into: 3).enumerated()), id: \.offset) { _, row in
                    HStack(spacing: 6) {
                        ForEach(row, id: \.self) { label in
                            if label == skipLabel {
                                CapsuleButton(title: label, kind: .destructive) {
                                    model.decide(.deny(message: "The user skipped this question in Claudius Island. Ask again or continue without it.", interrupt: false))
                                }
                            } else {
                                CapsuleButton(title: label, kind: .secondary) {
                                    let message = "The user answered from Claudius Island: \(label). Treat this as the answer to your question and continue."
                                    model.decide(.deny(message: message, interrupt: false))
                                }
                            }
                        }
                    }
                }
            }
        } else {
            HStack(spacing: 6) {
                CapsuleButton(title: "Allow", kind: .primary) {
                    model.decide(.allow(updatedInputJSON: nil))
                }
                CapsuleButton(title: "Deny", kind: .secondary) {
                    model.decide(.deny(message: "The user denied this in Claudius Island.", interrupt: false))
                }
            }
        }
    }

    private let skipLabel = "Skip"

    private func choiceLabels(for item: IslandModel.Item) -> [String] {
        let labels = item.questions.flatMap { $0.options.map(\.label) }
        let unique = labels.reduce(into: [String]()) { result, label in
            if !result.contains(label) { result.append(label) }
        }
        return Array(unique.prefix(6))
    }
}

private extension Array {
    func chunked(into size: Int) -> [[Element]] {
        guard size > 0 else { return [self] }
        return stride(from: 0, to: count, by: size).map { start in
            Array(self[start..<Swift.min(start + size, count)])
        }
    }
}

private struct CapsuleButton: View {
    enum Kind { case primary, secondary, quiet, destructive }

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
                .overlay {
                    if kind == .destructive {
                        Capsule(style: .continuous)
                            .strokeBorder(IslandPalette.danger.opacity(0.85), lineWidth: 1)
                    }
                }
                .foregroundStyle(foreground)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: title))
    }

    private var background: Color {
        switch kind {
        case .primary: return Color.white
        case .secondary: return Color.white.opacity(0.14)
        case .quiet: return Color.clear
        case .destructive: return Color.clear
        }
    }

    private var foreground: Color {
        switch kind {
        case .primary: return Color.black
        case .secondary: return Color.white
        case .quiet: return Color.white.opacity(0.55)
        case .destructive: return IslandPalette.danger
        }
    }
}
