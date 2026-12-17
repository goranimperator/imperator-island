# Notes

Working notes that are not user documentation. Read this before picking the repo up again.

## Scroll down opens the list (works, confirmed 2026-12-14)

A press and drag down from the menu bar never reached the app, so it was removed. A scroll is a single event, so it is the way in that works. A click on the icon opens the menu at once; the double click that opened the list was removed, and with it the half second the menu had to wait.

- `StatusItemController.installMenuBarScroll()` adds a global and a local `.scrollWheel` monitor. The global one sees scrolls that go to other apps, the local one sees the scroll over our own icon. Both call `menuBarScrolled`, and only one of them answers each event.
- The pointer must be in the menu bar band when the scroll arrives (`isInMenuBar`).
- `ScrollGesture` adds up the travel for 0.35 s and fires once; momentum events are ignored. A trackpad swipe of `IslandSwipe.threshold` (40 points) is enough, and a mouse wheel needs two or three notches (`wheelTravel` counts a notch as ten).
- Down opens the list, up closes it through `IslandController.dismissOpenList()`, the same path as a click outside. A single banner is left alone: its own scroll up still dismisses it.
- The open menu blocks the open step, because there is nothing to open then.
- A scroll inside the island never closes the list. Closing is a click outside, Escape, or a scroll up in the menu bar.

Log line to look for: `menu bar scroll, list opened`.

## The click through Notification Center (measured 2026-12-17, macOS 27.3)

`usernoted` gives a click to an app only for a caller with `com.apple.private.notificationcenter`, so the island presses the row in Notification Center instead (`NotificationCenterPress`).

- A row's `AXIdentifier` is the `uuid` of its record in the store. A stack shows the id of its newest row.
- The clock is `com.apple.menuextra.clock` in `com.apple.MenuBarAgent`.
- The panel's `AXPosition` can be set. macOS puts it back at every opening, and every opening has a new element, so it cannot be moved in advance.
- `AXCreated` comes about 20 ms after the clock is pressed and the first drawn frame about 110 ms after. Asking for the window list instead is too slow: a strip of the panel showed in about half of the openings.
- Close with Escape sent to Notification Center, never with the clock. The clock is a switch, and it opened the panel in full view when another app had just closed it.
- To measure: record only the windows of `com.apple.notificationcenterui` with ScreenCaptureKit and count changed pixels.

`--probe-press <bundle id> <app name> <uuid>` takes the same way as a click. It presses a real notification, so use one from a test app.
