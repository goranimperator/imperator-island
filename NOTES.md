# Notes

Working notes that are not user documentation. Read this before picking the repo up again.

## Swipe down does not open the list (open, 2026-12-06)

Status: broken in build 66409 and in every build before it. Double click on the status item opens the list; swipe down from the icon and swipe down elsewhere in the menu bar do nothing.

What is in place:

- `StatusItemClickOverlay` covers the status button. Its `mouseDown` is reached: `status click` logs appear. It reads a double click from timestamps, never `clickCount`, and arms a 0.5 s single click timer.
- After `mouseDown` it calls `trackDrag()`, which now waits in `NSApp.nextEvent(matching: [.leftMouseDragged, .leftMouseUp], until: .distantFuture, inMode: .eventTracking, dequeue: true)`. The first version used `NSWindow.nextEvent(matching:)`, which returns at once when the queue is empty and therefore never saw a drag. Replacing it did not fix the gesture.
- `mouseDragged` and `mouseUp` overrides exist, plus global and local monitors for the same two event types. None of them has ever logged a drag on the icon.
- `finishDragIfPending(from:)` compares the release point with the press point if the loop saw no events at all. No log has shown it firing either.
- Menu bar wide path: a global `leftMouseDown` monitor calls `menuBarPressed()`, which logs `menu bar press at x,y` only when the point is inside the menu bar band (`screen.frame.maxY - screen.visibleFrame.maxY`). `menuBarEnded()` judges the swipe on press point versus release point. No `menu bar press` line has been seen, so the press itself is likely never reported to the global monitor.

What to look at next:

1. Log while the user swipes: `log show --last 5m --info --debug --predicate 'subsystem == "com.goran.ImperatorIsland"' --style compact`. Presence or absence of `status event dragged`, `status event up`, `menu bar press at` tells which layer is dead.
2. If `status event dragged` shows but no `status drag started`, the movement threshold or `NSEvent.mouseLocation` is the problem.
3. If nothing at all shows, the status item is taking the drag in a tracking loop before the app sees it. Next candidate: a session `CGEvent` tap on `.leftMouseDragged` restricted to the menu bar band, which needs the Accessibility permission.
4. Menu bar path may need the same event tap, because global monitors can be skipped while the WindowServer runs its own menu bar tracking.

Do not claim the gesture works until a real swipe has been done by Goran and the log shows `swipe down, list shown true` or `menu bar swipe, list shown true`.
