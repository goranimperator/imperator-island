# Notes

Working notes that are not user documentation. Read this before picking the repo up again.

## Scroll down opens the list (works, confirmed 2026-12-14)

A press and drag down from the menu bar never reached the app, so it was removed. A scroll is a single event, so it is the way in that works, together with a double click on the icon.

- `StatusItemController.installMenuBarScroll()` adds a global and a local `.scrollWheel` monitor. The global one sees scrolls that go to other apps, the local one sees the scroll over our own icon. Both call `menuBarScrolled`, and only one of them answers each event.
- The pointer must be in the menu bar band when the scroll arrives (`isInMenuBar`).
- `ScrollGesture` adds up the travel for 0.35 s and fires once; momentum events are ignored. A trackpad swipe of `IslandSwipe.threshold` (40 points) is enough, and a mouse wheel needs two or three notches (`wheelTravel` counts a notch as ten).
- Down opens the list, up closes it through `IslandController.dismissOpenList()`, the same path as a click outside. A single banner is left alone: its own scroll up still dismisses it.
- The open menu blocks the open step, because there is nothing to open then.
- A scroll inside the island never closes the list. Closing is a click outside, Escape, or a scroll up in the menu bar.

Log line to look for: `menu bar scroll, list opened`.

## Not checked on a real gesture

- A scroll down inside the island (opening a row), and the pointer's row lookup in a scrolled list. The lookup reads the rows' drawn frames and has been checked by reading the code, not by scrolling.
