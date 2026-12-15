# Imperator Island

A menu bar app for macOS that turns notifications from every app into a Dynamic Island style pill at the top of the screen, and opens the app that sent one when you click it.

Started from the Claudius Island codebase, kept for its island geometry and menu bar panel. Everything that knew about Claude Code hooks is gone.

Requires macOS 27.2 or later. Built and tested on macOS 27.2 only.

Install at your own risk. The app is not notarized and carries no Apple Developer signature, so macOS cannot vouch for it. It is provided as is, with no warranty, under the MIT license.

## Install

Download the zip from Releases, unpack it and move `Imperator Island.app` to `/Applications`. The first launch is blocked by Gatekeeper: right-click the app and choose Open, or run `xattr -dr com.apple.quarantine "/Applications/Imperator Island.app"`.

## Permissions

- **Full Disk Access**, to read the notification store. See below for why there is no other way.
- **Notifications**, asked once, and only when an update is found, to announce it.

## Use

The pill appears by itself. Click it to open the sender, double click it for the list. In the menu bar, double click the icon, swipe down on it or scroll down over the bar to open the list; scroll up to close it. The menu has Test notification, Clear all, Open at Login, Settings, About and Quit.


## What it does

1. macOS writes each delivered notification to a store on disk.
2. The app checks that store every two seconds, and sooner when its files change, and picks up whatever is new.
3. The banner fades in at 300 points wide and 10 points above its resting place, then grows to its full width of 356 points and drops into place. It carries the sending app's icon on the left, a bold headline with its age, and up to two lines of text, with an ellipsis where the text runs out.
4. It collapses on its own after 1 to 5 seconds, set in Settings. The entry and the exit each take 0.30 s. The banner leaves the way it came: it shrinks back to 300 points wide, lifts 10 points and fades out. The hold starts once the banner has finished expanding.
5. A click on the pill opens the app that sent the notification.
6. A swipe down on the banner opens the list, and a swipe up dismisses it. Both are wired and unit tested in the direction math, but no real gesture has confirmed them yet.

Notifications that arrive while one is showing queue up and each gets the full display time.

Resting the pointer on the pill pauses the countdown, so there is time to click it. The pause is capped at ten seconds; after that the countdown resumes even with the pointer still there, and the island never stays on screen forever.

| Gesture | Result |
|---|---|
| Click the pill | Opens the sending app, island closes |
| Scroll down | Opens the list from the banner. In the open list it scrolls the rows; over a list that fits whole, it opens the row under the pointer to show its full text, and the next scroll down closes it again |
| Scroll up | Dismisses the pill. Inside the open list it only scrolls, and never closes the list |
| Click elsewhere | Dismiss |
| Escape | Dismiss |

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

No real scroll has been tried yet, so the scroll path is unconfirmed too. Watch for the line `menu bar scroll, list opened` in the log.

## The notification list

The list shows what is queued and what the island has already shown. It keeps the last 20 shown entries, newest first, so the gesture has something to open after a pill has collapsed. Opening an entry opens its app and drops the entry; Clear all drops everything at once.

A notification shows as an iPhone style banner: the app icon at 32 pt, a bold headline with its age at the right, and up to two lines of text under it (the subtitle and body as one run, cut with an ellipsis). Every banner and every row is real Liquid Glass, in the background chosen in Settings (Glass by default: `.clear` with a light dark tint). macOS draws that glass lit and refracting only in the window of the frontmost app, and flat and frosted in any other. The island's window answers yes to the two private AppKit questions that decide it (`_hasActiveAppearance` and `_hasActiveAppearanceIgnoringKeyFocus`), so its glass keeps the lit look with another app in front and without taking the keyboard. If a later macOS stops asking, the glass falls back to the frosted look. The list sits outside the glass container so each row can fade by its own opacity at the bottom, and a row is gone before it reaches the Clear all button, which floats over the bottom of the list in the same glass, as wide as its words. With fewer pills than the Max pills setting the list shows them all and Clear all sits right under the last one. At the top the list is cut at the menu bar's lower edge. Every banner and row is 356 points wide. There is no blurred background behind the list. Reduce Transparency is honoured by the system glass.

The list opens even when it has nothing to show, with `No notifications` in a glass island the size of a row and no Clear all button. Closing it does not replay the old entries as pills.

## Clear all

Both Clear all buttons, the one in the list and the one in the menu, clear at once, with no question first.
The button at the bottom of the queue clears the whole notification centre, not just the rows the island is holding. It cannot be undone. It floats over the list's bottom band, and rows fade out before they reach it. The button is only drawn when the list has rows.

- The queue empties and the reader's cursor resets, so the next notification that arrives is shown instead of skipped.
- The app's own delivered notifications are removed.
- The notification daemon is stopped, the rows in its store are deleted, and the daemon and Notification Center are started again.
- The delete is one transaction, so a failure leaves the store as it was. None of it runs on the main thread.
- Two seconds later the store is read back. If a step failed, or rows are still there, the button says "Clear failed" with the reason instead of claiming success.

## Settings

One page, no tabs.

- Keep on screen: 1, 2, 3, 4 or 5 seconds.
- Max pills: 4, 6, 8, 10 or 12 (default 8). The list shows this many pills at once and scrolls past that; with fewer pills it shows them all without scrolling. A change applies the next time the list opens.
- Background: Glass (default), Frost or Dark frost, the same three choices as the folder panel in Imperator Dock Folders. Glass is clear Liquid Glass, tinted darker as the Liquid Glass slider in System Settings, Appearance moves toward Tinted. Frost is frosted glass, and Dark frost is frosted glass over a dark fill. It applies to the banner, the rows and Clear all at once.
- Open at Login.
- Updates: a daily check of the latest GitHub release, Check Now, and a Download link. The one request sends only the app name and version.
- Access: Full Disk Access state, a button to open that pane, and Check again.
- Native banners: a button to the Notifications pane.
- Test notification.

There is no per app switch here. System Settings decides which apps may send notifications, and the store only holds what it delivered, so a second list of apps inside this app could only drift from that decision.

## The part macOS does not allow

There is no public API for reading another app's notifications. `UNUserNotificationCenter` only ever returns the caller's own. The app therefore reads the system store:

```
~/Library/Group Containers/group.com.apple.usernoted/db2/db
```

Sequoia and later keep it there, and this app requires macOS 27.2, so that is the only place it looks.

Three consequences, stated because they shape what you see:

- **Full Disk Access is required.** Without it the store cannot even be listed. Settings says so, and offers the pane and a re-check. The grant belongs to the bundle identifier and the signing certificate. The bundle id changed to `com.goranimperator.ImperatorIsland` when the app joined the Imperator naming, so a copy from before that needs the grant once more, and Open at Login has to be switched on again. The old login item stays listed under System Settings, General, Login Items until you remove it.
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

## Build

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
# designated => identifier "com.goranimperator.ImperatorIsland" and certificate root = H"f394..."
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

The suite covers:

- store reader against a fixture database with the real schema: cursor semantics, Cocoa epoch dates, the `presented` count, rows delivered after a time whatever their id, missing file versus unreadable, bundle identifier join, the combined read, and either of its two extra queries failing without losing the page
- plist decode: the `req` shape macOS writes, a wrapped shape, long key spellings, empty strings, garbage input, the nesting cap
- swipe direction with and without natural scrolling, threshold, multi-event accumulation
- the banner and list widths, the headline and detail lines, the age label, the Max pills list height and the form the hit test uses
- the queue rules: history list, live arrivals while it is open, reused record ids
- the delete in one transaction, and the Clear all sequence off the main thread
- one scroll gesture rule for the island and the menu bar, and event monitors that live only while the island is on screen
- the menu bar glyph as a template image, and the 8 pt badge dot
- release version comparison and the one time settings migration

The live store is not read in tests: it needs Full Disk Access, which a test process has no business holding. The fixture uses the schema the store is known to have, not a copy.

## Known limits

- Notifications are read, not intercepted. See above for latency and for why turning an app's notifications off silences the island too.
- The history lives in memory. The list keeps the last 20 shown entries until the app quits, and on launch it resumes from the last row it read, at most twenty rows back. A notification that lands while the app is closed or being rebuilt is shown when it opens again.
- A record id is reused once the newest row has been removed. The reader therefore also asks the store for rows delivered after the last one it showed, not only for rows above the cursor.
- One read asks the store three questions on one snapshot: rows above the cursor, rows delivered after the last shown one, and which held rows are gone. The first is the read. If one of the other two fails, the read still delivers its page and the log names the failed query.
- Apps that put no text in a notification show only their name.
- A Focus mode silences the banner, not the record. macOS still writes the row and marks it not presented. The island shows it anyway, so Do Not Disturb does not hide notifications from the island. The same flag is set on banners that were drawn, which is why it is not used as a filter.
- The store format is undocumented. The parser accepts the known shapes and drops a record it cannot read rather than stalling the stream.

## Release

```sh
make dist VERSION=x.y.z
make release VERSION=x.y.z
```

`dist` builds a universal zip in `dist/` and touches nothing in git. `release` bumps the version, commits, tags, pushes and publishes the GitHub release, and only runs on a clean tree.

## Layout

| Path | What it holds |
|---|---|
| `Sources/IslandCore` | Queue rules, store reader, Clear all sequence, gesture and monitor helpers, release version. Testable without a window server. |
| `Sources/ImperatorIslandApp` | AppKit and SwiftUI shell: island panel, status item, menu, settings, About, update check. |
| `Tests/IslandCoreTests` | Swift Testing suites for the core. |
| `Resources` | `Info.plist` and the app icon. |
| `GATES.md`, `NOTES.md` | Acceptance ledger and open problems. |

## License

MIT, see `LICENSE`.
