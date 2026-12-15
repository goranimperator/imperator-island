# Notes

Working notes that are not user documentation. Read this before picking the repo up again.

## Scroll down opens the list (works, confirmed 2026-12-14)

A drag is a press, some moves and a release, and none of the three reliably reaches the app from the menu bar. A scroll is a single event kind, so it is the way in that does not depend on the drag path.

- `StatusItemController.installMenuBarScroll()` adds a global and a local `.scrollWheel` monitor. The global one sees scrolls that go to other apps, the local one sees the scroll over our own icon. Both call `menuBarScrolled`, and only one of them answers each event.
- The pointer must be in the menu bar band when the scroll arrives (`isInMenuBar`).
- `ScrollGesture` adds up the travel for 0.35 s and fires once; momentum events are ignored. A trackpad swipe of `IslandSwipe.threshold` (40 points) is enough, and a mouse wheel needs two or three notches (`wheelTravel` counts a notch as ten).
- Down opens the list, up closes it through `IslandController.dismissOpenList()`, the same path as a click outside. A single banner is left alone: its own scroll up still dismisses it.
- The open menu blocks the open step, because there is nothing to open then.
- A scroll inside the island never closes the list. Closing is a click outside, Escape, or a scroll up in the menu bar.

Log line to look for: `menu bar scroll, list opened`.

## Press and drag down does not open the list (open, 2026-12-06)

Double click and scroll down open the list; a press on the icon (or in the menu bar) followed by a drag down is never delivered to the app.

What is in place:

- `StatusItemClickOverlay` covers the status button. Its `mouseDown` is reached (`status click` logs appear). It reads a double click from timestamps and arms a 0.5 s single click timer, then calls `trackDrag()`, which waits in `NSApp.nextEvent(matching: [.leftMouseDragged, .leftMouseUp], ...)`.
- `mouseDragged`, `mouseUp`, and global and local monitors for the same two event types exist. None of them has ever logged a drag on the icon.
- Menu bar wide: a global `leftMouseDown` monitor calls `menuBarPressed()`, which logs `menu bar press at x,y` only inside the menu bar band. That line has never been seen, so the press itself is probably not reported to the global monitor.

Next steps:

1. Log while swiping: `log show --last 5m --info --debug --predicate 'subsystem == "com.goranimperator.ImperatorIsland"' --style compact`. `status event dragged`, `status event up` and `menu bar press at` say which layer is dead.
2. If `status event dragged` shows but not `status drag started`, the movement threshold (`IslandSwipe.hasMoved`) or `NSEvent.mouseLocation` is the problem.
3. If nothing shows, the status item runs its own tracking loop before the app sees the drag. The next candidate is a session `CGEvent` tap on `.leftMouseDragged` in the menu bar band, which needs the Accessibility permission.

Do not call the gesture working until a real swipe has been done and the log shows `status swipe down, list opened` or `menu bar swipe, list opened`.

## Not checked on a real gesture

- A scroll down inside the island (opening a row), and the pointer's row lookup in a scrolled list. The lookup reads the rows' drawn frames and has been checked by reading the code, not by scrolling.
