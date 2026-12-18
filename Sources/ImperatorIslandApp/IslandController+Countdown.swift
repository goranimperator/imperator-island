import AppKit
import IslandCore
import SwiftUI
import os

@MainActor
extension IslandController {
    /// The island closes itself after the chosen number of seconds. The timer only
    /// runs while the pill is collapsed: a list the user asked for stays until it is
    /// dismissed, and starts its countdown again if it is collapsed by hand.
    func scheduleCollapse() {
        cancelCollapse()
        guard model.phase == .collapsed else { return }
        // A new pill gets a fresh hover budget, and only here.
        hoverBudget = hoverPauseLimit
        // The entry takes 0.30 s. Counting from the moment the pill appears would shave
        // that off the hold, so the clock starts once it has finished expanding.
        let hold = TimeInterval(AppSettings.clamp(displaySeconds()))
        startCountdown(hold + IslandMotion.pillInDuration, reason: "display time \(Int(hold)) s")
    }

    func startCountdown(_ seconds: TimeInterval, reason: String) {
        countdownDeadline = Date.now.addingTimeInterval(seconds)
        pausedRemaining = nil
        // The hover budget is reset by `scheduleCollapse`, never here: this function also
        // runs when the budget ends a pause, and resetting it there would let the next
        // tick pause again, so the ten seconds would start over forever.
        hoverLimitTask?.cancel()
        hoverLimitTask = nil
        collapseTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard let self, !Task.isCancelled else { return }
            guard self.model.phase == .collapsed else { return }
            self.logger.info("dismiss: \(reason, privacy: .public)")
            // The item stays in the model until the panel is off screen. Clearing it
            // first emptied the hosted tree during the shrink, which reset the layer and
            // made the island vanish instead of scaling back.
            self.beginClose(dismissing: true)
        }
    }

    /// The pill may only be up for three seconds, which is not enough time to find it
    /// with the pointer and click. While the pointer rests on the form the countdown
    /// stops, and what is left of it starts again when the pointer leaves.
    func pauseCountdown() {
        guard let deadline = countdownDeadline, collapseTask != nil, hoverBudget > 0.05 else { return }
        let remaining = max(0, deadline.timeIntervalSinceNow)
        collapseTask?.cancel()
        collapseTask = nil
        countdownDeadline = nil
        pausedRemaining = remaining
        pauseStartedAt = .now
        logger.info(
            "countdown paused, \(remaining, format: .fixed(precision: 1), privacy: .public) s left, \(self.hoverBudget, format: .fixed(precision: 1), privacy: .public) s hover budget left"
        )
        hoverLimitTask?.cancel()
        let cap = min(hoverBudget, hoverPauseLimit)
        hoverLimitTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(cap))
            guard let self, !Task.isCancelled else { return }
            // The cap is spent from the budget here, and the clock starts again with
            // whatever time the pill had left. A pointer that stays, or comes back,
            // cannot buy another pause.
            self.hoverBudget = max(0, self.hoverBudget - cap)
            self.pauseStartedAt = nil
            self.logger.info("hover budget spent, countdown resumes")
            self.resumeCountdown()
        }
    }

    /// Ends the pause, whether the pointer left or the budget ran out.
    func resumeCountdown() {
        // Asked on every frame while the pointer is outside: nothing to undo is the usual
        // answer, and it should cost nothing.
        guard hoverLimitTask != nil || pauseStartedAt != nil || pausedRemaining != nil else { return }
        hoverLimitTask?.cancel()
        hoverLimitTask = nil
        if let started = pauseStartedAt {
            hoverBudget = max(0, hoverBudget - Date.now.timeIntervalSince(started))
            pauseStartedAt = nil
        }
        guard let remaining = pausedRemaining, model.phase == .collapsed else { return }
        pausedRemaining = nil
        logger.info("countdown resumed, \(remaining, format: .fixed(precision: 1), privacy: .public) s left")
        startCountdown(remaining, reason: "display time \(Int(ceil(remaining))) s after hovering")
    }

    func cancelCollapse() {
        collapseTask?.cancel()
        collapseTask = nil
        hoverLimitTask?.cancel()
        hoverLimitTask = nil
        countdownDeadline = nil
        pausedRemaining = nil
        pauseStartedAt = nil
        hoverBudget = 0
    }
}
