import AppKit
import Foundation
import IslandCore
import Observation
import SwiftUI

@Observable
@MainActor
final class IslandModel {
    enum Phase {
        case hidden
        case collapsed
        case expanded
    }

    struct Item: Identifiable, Equatable {
        let id: Int64
        var notification: IslandNotification
        var appName: String

        static func == (lhs: Item, rhs: Item) -> Bool {
            lhs.id == rhs.id
        }
    }

    var phase: Phase = .hidden
    /// 0 while hidden, 1 while shown. The panel is already at its final size when
    /// this animates, so the presentation is a compositor scale instead of a
    /// window resize per frame.
    var presentScale: CGFloat = 0
    var item: Item?
    var queued: [Item] = []
    var contentWidth: CGFloat = IslandMetrics.expandedWidth

    var onChange: (() -> Void)?
    /// Queue only changed. Kept apart from `onChange` because the island must not
    /// re-measure or restart its countdown for something it is not showing yet.
    var onQueueChange: (() -> Void)?
    var onOpen: ((Item) -> Void)?

    func present(_ notification: IslandNotification, appName: String) {
        let newItem = Item(id: notification.id, notification: notification, appName: appName)
        if item != nil {
            // One at a time. A burst of notifications queues up and each gets the
            // full display time, which is what a stack of banners does too.
            queued.append(newItem)
            onQueueChange?()
            return
        }
        item = newItem
        phase = .collapsed
        onChange?()
    }

    func expand() {
        guard item != nil else { return }
        phase = .expanded
        onChange?()
    }

    /// Swipe up, a click elsewhere, or the auto collapse timer.
    func dismiss() {
        guard item != nil else { return }
        item = nil
        phase = .hidden
        onChange?()
    }

    /// A click on the pill, or the Open app button in the preview.
    func open() {
        guard let item else { return }
        onOpen?(item)
    }

    func clearQueue() {
        queued.removeAll()
        item = nil
        phase = .hidden
        onQueueChange?()
        onChange?()
    }

    /// Pops the next waiting item once the island has closed. No-op when something
    /// newer already took the screen or the queue ran dry.
    func presentNext() {
        guard item == nil, !queued.isEmpty else { return }
        item = queued.removeFirst()
        phase = .collapsed
        onQueueChange?()
        onChange?()
    }
}
