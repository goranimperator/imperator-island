import AppKit
import IslandCore
import SwiftUI
import os

@MainActor
extension IslandController {
    // MARK: - Pointer and hit shape

    /// The island's event monitors, installed when it comes on screen and removed when it
    /// leaves. Every handler runs on the main thread, which is where AppKit delivers
    /// monitor events, so none of them hops through a task per event.
    func makeMonitors() -> [Any] {
        var made: [Any?] = []

        // Mouse movement needs no accessibility grant. These see the moves that go to other
        // apps; the moves that land on the island itself come through its tracking area.
        for mask in [NSEvent.EventTypeMask.mouseMoved, .leftMouseDragged] {
            made.append(NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] _ in
                self?.updatePointerHit()
            })
        }

        // A click anywhere else closes the notification, the way a banner is dismissed.
        // It never opens the app: that is the island's own click.
        made.append(NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self, self.model.item != nil || self.model.phase == .expanded else { return }
            if self.isOverForm(NSEvent.mouseLocation) { return }
            self.logger.info("dismiss: click outside the island")
            self.dismissIsland()
        })

        // A click the panel passes through lands in another app and is invisible to a
        // local monitor. This one says so, which is the difference between a missed click
        // and a click the island never saw.
        made.append(NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] _ in
            guard let self, self.panel.isVisible, self.model.item != nil else { return }
            let point = NSEvent.mouseLocation
            guard self.isOverForm(point) else { return }
            self.hitLogger.notice(
                "click passed through: \(Int(point.x)),\(Int(point.y)) reached \(self.panel.ignoresMouseEvents ? "the app behind" : "the panel", privacy: .public)"
            )
        })

        // The global monitors never see a click that lands in one of our own windows, so a
        // click in the settings window or on a transparent part of the panel needs this
        // one. It also logs every mouse down in our own app, with where it landed and
        // which form was up: the only place the gate can read the decision from.
        made.append(NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] event in
            guard let self else { return event }
            let point = NSEvent.mouseLocation
            let expanded = self.model.phase == .expanded
            let inside = self.isOverForm(point)
            self.hitLogger.info(
                "mouseDown \(Int(point.x)),\(Int(point.y)) form \(expanded ? "list" : "pill", privacy: .public) \(inside ? "inside" : "outside", privacy: .public)"
            )
            guard self.model.item != nil || self.model.phase == .expanded, event.window !== self.panel else {
                return event
            }
            self.logger.info("dismiss: click in another of our windows")
            self.dismissIsland()
            return event
        })

        return made.compactMap { $0 }
    }

    func startPointerTracking() {
        monitors.activate()
        guard !isTrackingPointer else { return }
        isTrackingPointer = true
        updatePointerHit()
        hitLogger.info("pointer tracking on, monitors \(self.monitors.count)")
    }

    func stopPointerTracking() {
        monitors.deactivate()
        guard isTrackingPointer else { return }
        isTrackingPointer = false
        panel.ignoresMouseEvents = false
        hitLogger.info("pointer tracking off")
    }

    /// Whether a point on screen is over the drawn island: the banner, or the open list's
    /// rows. The exact shape, with no margin: one point outside the visible edge belongs
    /// to the app behind. The margin belongs to hit testing, which only runs once a click
    /// already reached the panel.
    func isOverForm(_ point: NSPoint, margin: CGFloat = 0) -> Bool {
        IslandHitShape.contains(
            point: point,
            in: panel.frame,
            expanded: model.phase == .expanded,
            margin: margin
        )
    }

    /// Follows the pointer: clicks pass through to the app behind everywhere outside the
    /// form, and a pointer resting on the form holds the countdown. Called when the pointer
    /// moves (global monitors for moves that go to other apps, the tracking area for moves
    /// over the island) and on every frame while the island moves under a still pointer.
    func updatePointerHit() {
        guard isTrackingPointer, panel.isVisible else { return }
        let inside = isOverForm(NSEvent.mouseLocation)
        let shouldIgnore = !inside
        // Both calls are idempotent, so they cover the case where the island appears
        // under a pointer that was already in place.
        if inside {
            pauseCountdown()
        } else {
            resumeCountdown()
        }
        guard panel.ignoresMouseEvents != shouldIgnore else { return }
        panel.ignoresMouseEvents = shouldIgnore
        hitLogger.info("pointer \(inside ? "inside" : "outside", privacy: .public) the form, clicks \(shouldIgnore ? "pass through" : "land", privacy: .public)")
    }
}
