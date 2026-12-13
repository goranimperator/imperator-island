# Notes

Working notes that are not user documentation. Read this before picking the repo up again.

## Scroll down opens the list (added 2026-12-10, not yet tried for real)

A drag is a press, some moves and a release, and none of the three reliably reaches the app
from the menu bar. A scroll is a single event kind, so it is the way in that does not depend
on the drag path at all.

- `StatusItemController.installMenuBarScroll()` adds a global and a local `.scrollWheel`
  monitor. The global one sees scrolls that go to other apps, the local one sees the scroll
  over our own icon. Both call `menuBarScrolled`, and only one of them answers each event.
- The pointer must be in the menu bar band when the scroll arrives, judged by the same
  `isInMenuBar` as the press path.
- Travel is accumulated for 0.35 s and one gesture opens the list once. Momentum events are
  ignored, since inertia keeps arriving after the fingers lift.
- Downward travel of `IslandSwipe.threshold` (40 points) opens. A trackpad reports real
  points; a mouse wheel reports about three points a notch and no phase, so `wheelTravel`
  counts a notch as ten. Two or three notches are enough.
- Upward travel of the same threshold closes the open list again, through
  `IslandController.dismissOpenList()`. That is the click-outside path, so the list leaves
  with the usual shrinking exit. A pill on its own is left alone: its own scroll up still
  dismisses it.
- The menu panel being open blocks the open step, because there is nothing to open then.

A scroll inside the island never closes the list, whether or not the rows scroll. The rule
is that scroll belongs to the list it is over, and closing is a click outside, Escape, or a
scroll up in the menu bar.

What to check: scroll down over the bar or the icon and look for
`menu bar scroll, list opened`. If nothing appears, the app may need the Accessibility
permission before a global scroll monitor reports anything. That is the first thing to look
at.

## Swipe down does not open the list (open, 2026-12-06)

Status: broken in build 66409 and in every build before it. Double click on the status item opens the list; swipe down from the icon and swipe down elsewhere in the menu bar do nothing.

What is in place:

- `StatusItemClickOverlay` covers the status button. Its `mouseDown` is reached: `status click` logs appear. It reads a double click from timestamps, never `clickCount`, and arms a 0.5 s single click timer.
- After `mouseDown` it calls `trackDrag()`, which now waits in `NSApp.nextEvent(matching: [.leftMouseDragged, .leftMouseUp], until: .distantFuture, inMode: .eventTracking, dequeue: true)`. The first version used `NSWindow.nextEvent(matching:)`, which returns at once when the queue is empty and therefore never saw a drag. Replacing it did not fix the gesture.
- `mouseDragged` and `mouseUp` overrides exist, plus global and local monitors for the same two event types. None of them has ever logged a drag on the icon.
- `finishDragIfPending(from:)` compares the release point with the press point if the loop saw no events at all. No log has shown it firing either.
- Menu bar wide path: a global `leftMouseDown` monitor calls `menuBarPressed()`, which logs `menu bar press at x,y` only when the point is inside the menu bar band (`screen.frame.maxY - screen.visibleFrame.maxY`). `menuBarEnded()` judges the swipe on press point versus release point. No `menu bar press` line has been seen, so the press itself is likely never reported to the global monitor.

What to look at next:

1. Log while the user swipes: `log show --last 5m --info --debug --predicate 'subsystem == "com.goranimperator.ImperatorIsland"' --style compact`. Presence or absence of `status event dragged`, `status event up`, `menu bar press at` tells which layer is dead.
2. If `status event dragged` shows but no `status drag started`, the movement threshold or `NSEvent.mouseLocation` is the problem.
3. If nothing at all shows, the status item is taking the drag in a tracking loop before the app sees it. Next candidate: a session `CGEvent` tap on `.leftMouseDragged` restricted to the menu bar band, which needs the Accessibility permission.
4. Menu bar path may need the same event tap, because global monitors can be skipped while the WindowServer runs its own menu bar tracking.

Do not claim the gesture works until a real swipe has been done by Goran and the log shows `status swipe down, list opened` or `menu bar swipe, list opened`.
