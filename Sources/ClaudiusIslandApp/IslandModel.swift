import AppKit
import SwiftUI
import NotifyCore

@MainActor
final class IslandModel: ObservableObject {
    enum Phase {
        case hidden
        case collapsed
        case expanded
    }

    struct Item: Identifiable, Equatable, Codable {
        let id: UUID
        var stored: StoredEvent
        var pendingRequestId: UUID?
        var questions: [AskQuestion]
        var toolInput: String?
    }

    @Published var phase: Phase = .hidden
    /// 0 while hidden, 1 while shown. The panel is already at its final size when
    /// this animates, so the presentation is a compositor scale instead of a
    /// window resize per frame.
    @Published var presentScale: CGFloat = 0
    @Published var item: Item?
    @Published var queued: [Item] = []
    @Published var contentWidth: CGFloat = IslandMetrics.expandedWidth

    var onChange: (() -> Void)?
    var onDecision: ((UUID, Decision) -> Void)?
    var persist: (([Item]) -> Void)?

    func present(stored: StoredEvent, pendingRequestId: UUID?, questions: [AskQuestion], toolInput: String?) {
        let newItem = Item(
            id: UUID(),
            stored: stored,
            pendingRequestId: pendingRequestId,
            questions: questions,
            toolInput: toolInput
        )
        if item != nil {
            queued.append(newItem)
            saveQueue()
            return
        }
        item = newItem
        phase = .collapsed
        saveQueue()
        onChange?()
    }

    /// The visible item first, then the queue, which is exactly the order they are
    /// presented in. A restart restores that order.
    private func saveQueue() {
        var items: [Item] = []
        if let item { items.append(item) }
        items.append(contentsOf: queued)
        persist?(items)
    }

    /// Brings back whatever was waiting when the app quit. Pending requests are
    /// kept as read only items: the hook connection that carried them died with the
    /// old process, so a decision has no one left to answer to.
    func restore(_ items: [Item]) {
        guard self.item == nil, queued.isEmpty, !items.isEmpty else { return }
        var restored = items.map { value -> Item in
            var copy = value
            copy.pendingRequestId = nil
            return copy
        }
        item = restored.removeFirst()
        queued = restored
        phase = .collapsed
        saveQueue()
        onChange?()
    }

    /// Visible item plus everything waiting behind it.
    var pendingCount: Int {
        (item == nil ? 0 : 1) + queued.count
    }

    /// Empties the island and the saved queue. Pending requests are denied so no
    /// hook is left waiting for a decision nobody will make.
    func clearQueue() {
        var all: [Item] = []
        if let item { all.append(item) }
        all.append(contentsOf: queued)
        for waiting in all {
            if let pendingId = waiting.pendingRequestId {
                onDecision?(pendingId, .deny(message: "The user cleared the queue in Claudius Island.", interrupt: false))
            }
        }
        queued.removeAll()
        item = nil
        phase = .hidden
        saveQueue()
        onChange?()
    }

    func expand() {
        guard item != nil else { return }
        phase = .expanded
        onChange?()
    }

    func collapse() {
        guard phase == .expanded else { return }
        phase = .collapsed
        onChange?()
    }

    /// Swipe up and the OK button.
    func dismiss() {
        finish(with: .deny(message: "The user dismissed the request in Claudius Island.", interrupt: false))
    }

    /// Allow, Deny and the answer buttons.
    func decide(_ decision: Decision) {
        finish(with: decision)
    }

    /// Sends the decision, then clears the screen. Every button ends here, so the
    /// island closes the same way whichever one was pressed. The controller calls
    /// `presentNext` once the panel is really gone, so the next pill cannot race the
    /// close and be ordered out by it. A fixed delay here did exactly that: the two
    /// timers drifted and the island sometimes reopened for a frame, then vanished.
    private func finish(with decision: Decision) {
        guard let current = item else { return }
        if let pendingId = current.pendingRequestId {
            onDecision?(pendingId, decision)
        }
        item = nil
        phase = .hidden
        saveQueue()
        onChange?()
    }

    /// Pops the next waiting item once the island has closed. No-op when something
    /// newer already took the screen or the queue ran dry.
    func presentNext() {
        guard item == nil, !queued.isEmpty else { return }
        item = queued.removeFirst()
        phase = .collapsed
        saveQueue()
        onChange?()
    }
}
