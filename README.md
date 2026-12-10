# Imperator Island

A menu bar app for macOS that turns notifications from every app into a Dynamic Island style pill at the top of the screen, and opens the app that sent one when you click it.

Started from the Claudius Island codebase, kept for its island geometry and menu bar panel. Everything that knew about Claude Code hooks is gone.

## What it does

1. macOS writes each delivered notification to a store on disk.
2. The app reads that store half a second at a time and picks up whatever is new.
3. The pill fades in at 200 points wide and 10 points above its resting place, then grows to its full width and drops into place. It carries the sending app's icon on the left and as much of the title and summary as fits beside it, capped at 300 points, with an ellipsis where the text runs out.
4. It collapses on its own after 1 to 5 seconds, set in Settings. The entry and the exit each take 0.30 s. The pill leaves the way it came: it shrinks back to 200 points wide, lifts 10 points and fades out. The hold starts once the pill has finished expanding.
5. A click on the pill opens the app that sent the notification.
6. A swipe down on the pill is meant to open a preview with the full text and an Open app button, and a swipe up to dismiss. Both are wired and unit tested in the direction math, but no real gesture has confirmed them yet.

Notifications that arrive while one is showing queue up and each gets the full display time.

Resting the pointer on the pill pauses the countdown, so there is time to click it. The pause is capped at ten seconds; after that the countdown resumes even with the pointer still there, and the island never stays on screen forever.

| Gesture | Result |
|---|---|
| Click the pill | Opens the sending app, island closes |
| Scroll down | Scrolls the list. Over a list that fits whole, it opens the row: full text, time, Open app, Dismiss |
| Scroll up | Dismisses the pill. Inside the open list it only scrolls, and never closes the list |
| Click elsewhere | Dismiss |
| Escape | Dismiss |
| Click in preview | Nothing. The buttons are the actions there |

Scrolls inside the island are read by the panel's own `scrollWheel`, not by the menu bar path, so they are a separate mechanism from the gesture that is broken there. A scroll never closes the open list: a list you cannot scroll away from by accident stays open until you click outside, press Escape or scroll up in the menu bar. No log line shows a real scroll inside the island yet, so treat that part as intended behavior until it has been tried.

## The menu bar icon

| Gesture | Result |
|---|---|
| Click | The menu, half a second later |
| Double click | The notification list |
| Right click | The menu, at once |
| Scroll down | The notification list. Over the icon or anywhere in the menu bar |
| Scroll up | Closes the open list. A single pill is left alone |
| Swipe down | Nothing yet. The drag never reaches the app, see below and NOTES.md |

The half second before the menu is deliberate: the app has to know the first click is not the start of a double click. The window is the app's own 0.5 s, not the system's double click setting, which can be nearly two seconds.

Clicks are read by hand, from a transparent view over the status button. Two mouse downs within half a second are a double click; `clickCount` reports 1 for both clicks on macOS 27 and cannot be used.

Scroll down opens the list as well, from the icon and from anywhere in the menu bar. A trackpad swipe of 40 points is enough, and a mouse wheel needs two or three notches. A scroll is one event, so there is no press and release to lose on the way, which is why it works where a drag does not.

A drag down is meant to do the same, and it does not work. The code is there (a hand written drag loop on the icon, and a global monitor over the menu bar band), but no drag is delivered to the app, in either place. Double click and scroll down are the ways in for now. NOTES.md records what was tried and the next step.

No real scroll has been tried yet, so the scroll path is unconfirmed too. Watch for the line `menu bar scroll, list shown true` in the log.

## The notification list

The list shows what is queued and what the island has already shown. It keeps the last 20 shown entries, newest first, so the gesture has something to open after a pill has collapsed. Opening an entry opens its app and drops the entry; Clear all drops everything.

The list opens even when it has nothing to show, with the line `No notifications` and no Clear all button. Closing it does not replay the old entries as pills.

## Clear all

The button at the bottom of the queue clears the whole notification centre, not just the rows the island is holding. It cannot be undone. It floats over the list's bottom band, and rows fade out before they reach it. The button is only drawn when the list has rows.

- The queue empties and the reader's cursor resets, so the next notification that arrives is shown instead of skipped.
- The app's own delivered notifications are removed.
- The notification daemon is stopped, the rows in its store are deleted, and the daemon and Notification Center are started again.
- Two seconds later the store is read back. If a step failed, or rows are still there, the button says "Clear failed" with the reason instead of claiming success.

## Settings

**General**
- Keep on screen: 1, 2, 3, 4 or 5 seconds.
- Open at Login.
- Access: Full Disk Access state, a button to open that pane, and Check again.
- Native banners: a button to the Notifications pane.
- Test notification.

**Apps**
- Every installed app with a switch. On means the island shows it; off means its notifications are dropped before they reach the island.
- Search field, and Choose Apps… for a bundle the scan cannot reach.
- A section for bundle identifiers the store has shown that the scan did not find, so a web app is never invisible here.
- Scan external drives, on by default, three levels below the drive root.

## The part macOS does not allow

There is no public API for reading another app's notifications. `UNUserNotificationCenter` only ever returns the caller's own. The app therefore reads the system store:

```
~/Library/Group Containers/group.com.apple.usernoted/db2/db
```

Sequoia and later keep it there; older systems used `$(getconf DARWIN_USER_DIR)/com.apple.notificationcenter/db2/db`, and both are probed.

Three consequences, stated because they shape what you see:

- **Full Disk Access is required.** Without it the store cannot even be listed. Settings says so, and offers the pane and a re-check. A rebuild of the ad-hoc signed bundle can drop the grant; if the island goes quiet after `make bundle`, re-add the app in that pane.
- **The store is written a few seconds after the banner is drawn.** The island can therefore appear a few seconds after the notification was delivered. A notification the sender withdraws inside that window never reaches the island at all.
- **Turning notifications off does not work.** With Allow notifications off, macOS never delivers the notification, so nothing is written and there is nothing to read. The way to keep the island as the only place a notification appears is to turn off Desktop for each app in Notifications and leave Allow notifications and Notification Center on.

## Clicking through to the notification

The store carries text and a bundle identifier, nothing that names a row inside Mail, Messages or Logic. So a click raises the app that sent the notification, with its windows: a running app is activated, a closed one is launched. Selecting that exact message or bounce inside the app is not something macOS offers a third party.

## Toolchain

Newest of everything, no version held back:

| Thing | Value |
|---|---|
| macOS | 27.2.1, arm64 |
| Swift | 6.4.2 |
| `swift-tools-version` | 6.4 |
| `platforms` | `.macOS("27.2")`, which also stamps `sdk 27.2` into the binary |
| Language mode | Swift 6 in every target |
| Isolation | `defaultIsolation(MainActor.self)` for the app target |
| State | Observation (`@Observable`), no Combine and no `ObservableObject` |
| Tests | Swift Testing (`@Suite`, `@Test`, `#expect`), no XCTest |

Check the stamp after a build:

```sh
otool -l build/ImperatorIsland.app/Contents/MacOS/ImperatorIsland | awk '/LC_BUILD_VERSION/,/^$/' | grep -E "minos|sdk"
```

Expect `minos 27.2` and `sdk 27.2`.

## Build and run

```sh
make bundle
open build/ImperatorIsland.app
```

The bundle is signed with a fixed identity, `Imperator Dev`, not ad hoc, and the
identity is checked before the build starts. Reason: Full Disk Access is a TCC grant
keyed to the bundle path plus the code requirement. An ad-hoc requirement contains
the cdhash, so every rebuild looks like a different app and the grant is dropped.
With a certificate the requirement names the certificate, the grant survives.

```sh
codesign -d -r- build/ImperatorIsland.app
# designated => identifier "com.goran.ImperatorIsland" and certificate root = H"f394..."
```

Another identity name, for a machine without that certificate:

```sh
make bundle SIGN_IDENTITY="Apple Development: your name (TEAMID)"
```

A fresh copy on the Desktop as `Imperator Island.app`:

```sh
make desktop
```

Install into `/Applications` and use that copy:

```sh
make install
```

The installed path never changes between builds, which is what makes the Full Disk
Access grant below keep working. `make install` quits a running copy first, so two
menu bar items never appear. `make uninstall` removes it.

Granting Full Disk Access, once:

1. Open System Settings, Privacy and Security, Full Disk Access.
2. Click `+`, then choose `Imperator Island` in Applications. Finder's Go to Folder
   (`Shift` `Command` `G`) reaches `/Applications/Imperator Island.app`.
3. Switch it on. The app is already running; press Check again in its Settings if the
   island does not pick it up within a few seconds.

The app is a menu bar item with a capsule glyph and no Dock icon (`LSUIElement`). Quit is in that menu.

## Verification

```sh
swift test
```

82 tests in 13 suites:

- store reader against a fixture database with the real schema: cursor semantics, Cocoa epoch dates, the `presented` count, rows delivered after a time whatever their id, missing file versus unreadable, bundle identifier join, the combined read, and either of its two extra queries failing without losing the page
- plist decode: the `req` shape macOS writes, a wrapped shape, long key spellings, empty strings, garbage input, the nesting cap
- swipe direction with and without natural scrolling, threshold, multi-event accumulation
- pill width clamping and the macOS text limits
- the menu bar glyph as a template image, and its red badge

The live store is not read in tests: it needs Full Disk Access, which a test process has no business holding. The fixture uses the schema the store is known to have, not a copy.

## Known limits

- Notifications are read, not intercepted. See above for latency and for why turning an app's notifications off silences the island too.
- The history lives in memory. The list keeps the last 20 shown entries until the app quits, and on launch it resumes from the last row it read, at most twenty rows back. A notification that lands while the app is closed or being rebuilt is shown when it opens again.
- A record id is reused once the newest row has been removed. The reader therefore also asks the store for rows delivered after the last one it showed, not only for rows above the cursor.
- One read asks the store three questions on one snapshot: rows above the cursor, rows delivered after the last shown one, and which held rows are gone. The first is the read. If one of the other two fails, the read still delivers its page and the log names the failed query.
- Apps that put no text in a notification show only their name.
- A Focus mode silences the banner, not the record. macOS still writes the row and marks it not presented. The island shows it anyway, so Do Not Disturb does not hide notifications from the island. The same flag is set on banners that were drawn, which is why it is not used as a filter.
- The store format is undocumented. The parser accepts the known shapes and drops a record it cannot read rather than stalling the stream.
