<p align="center"><img src="docs/icon.png" width="128" alt="Imperator Island icon"></p>

<h1 align="center">Imperator Island</h1>

<p align="center">A macOS menu bar app that shows notifications from every app as an iPhone style banner under the menu bar, and opens the app that sent one when you click it.</p>

<p align="center">Requires macOS 27.2 or later. Built and tested on macOS 27.2 only.</p>

<p align="center">Install at your own risk. The app is not notarized and carries no Apple Developer signature, so macOS cannot vouch for it. It is provided as is, with no warranty, under the MIT license.</p>

## Install

Download the zip from Releases, unpack it and move `Imperator Island.app` to `/Applications`. The first launch is blocked by Gatekeeper: right-click the app and choose Open, or run `xattr -dr com.apple.quarantine "/Applications/Imperator Island.app"`.

## Permissions

- **Full Disk Access**, to read the notification store. See below for why there is no other way.
- **Notifications**, asked once, and only when an update is found, to announce it.

## Use

The banner appears by itself. Click it to open the sender, double click it for the list. In the menu bar, double click the icon or scroll down over the bar to open the list; scroll up to close it. The menu has Open at Login, Settings, About and Quit.

## What it does

1. macOS writes each delivered notification to a store on disk.
2. The app checks that store every two seconds, and sooner when its files change, and picks up whatever is new.
3. The banner fades in at 300 points wide and 10 points above its resting place, then grows to its full width of 356 points and drops into place. It shows the sending app's icon, a bold headline with its age, and up to two lines of text, with an ellipsis where the text runs out.
4. It collapses on its own after 1 to 5 seconds, set in Settings. The entry and the exit each take 0.30 s, and the exit is the entry in reverse. The hold starts once the banner has finished expanding.
5. A click on the banner opens the app that sent the notification.

Notifications that arrive while one is showing queue up and each gets the full display time. Resting the pointer on the banner pauses the countdown, capped at ten seconds, so there is time to click it.

| Gesture | Result |
|---|---|
| Click the banner | Opens the sending app, island closes |
| Double click the banner | Opens the list |
| Scroll down | Opens the list from the banner. In the open list it scrolls the rows; over a list that fits whole, it opens the row under the pointer to show its full text, and the next scroll down closes it again |
| Scroll up | Dismisses the banner. In the open list it only scrolls and never closes it |
| Click elsewhere, Escape | Dismiss |

A list stays open until you click outside, press Escape or scroll up in the menu bar.

## The menu bar icon

| Gesture | Result |
|---|---|
| Click | The menu, half a second later |
| Double click | The notification list |
| Right click | The menu, at once |
| Scroll down, over the icon or anywhere in the menu bar | The notification list |
| Scroll up | Closes the open list. A single banner is left alone |
| Press and drag down | Nothing. The drag is never delivered to the app, see NOTES.md |

The half second before the menu is deliberate: the app has to know the first click is not the start of a double click. The window is the app's own 0.5 s, not the system's double click setting, which can be nearly two seconds. Clicks are read by hand from a transparent view over the status button, because `clickCount` reports 1 for both clicks on macOS 27.

There is no per app switch. System Settings decides which apps may send notifications, and the store only holds what it delivered, so a second list inside this app could only drift from that decision.

## The notification list

The list shows what is queued and what the island has already shown. It keeps the last 20 shown entries, newest first, so the gesture has something to open after a banner has collapsed. Opening an entry opens its app and drops the entry; Clear all drops everything at once. Closing the list does not replay the entries as banners. With nothing to show it opens as `No notifications` in a glass island the size of a row, with no Clear all button.

Every banner and row is real Liquid Glass, 356 points wide, in the background chosen in Settings. The rules for the glass are in the BrandBook, section 24. What is specific to this app:

- The window's top edge is the menu bar's lower edge, and the list is cut there. The first row sits 11 points below it.
- The list is as tall as the Max pills setting, or as its rows if they are fewer, and scrolls past that. Rows fade out in the 12 points above Clear all, which floats over the bottom of the list.
- The island answers two private AppKit questions (`_hasActiveAppearance`, `_hasActiveAppearanceIgnoringKeyFocus`) so its glass stays lit with another app in front. If a macOS update stops AppKit asking, the glass looks frosted and nothing else breaks.

## Clear all

The Clear all button in the list clears at once, with no question first, and it cannot be undone. They clear the whole notification centre, not just the rows the island is holding.

- The queue empties and the reader's cursor resets, so the next notification is shown instead of skipped.
- The app's own delivered notifications are removed.
- The notification daemon is stopped, the rows in its store are deleted in one transaction, and the daemon and Notification Center are started again. None of it runs on the main thread, and a failure leaves the store as it was.
- Two seconds later the store is read back. If a step failed, or rows are still there, the button says "Clear failed" with the reason.

## Settings

One page, no tabs.

- Keep on screen: 1, 2, 3, 4 or 5 seconds.
- Max pills: 4, 6, 8, 10 or 12 (default 8). A change applies the next time the list opens.
- Background: Glass (default), Frost or Dark frost, the same three choices as the folder panel in Imperator Dock Folders. Glass is clear Liquid Glass, tinted darker as the Liquid Glass slider in System Settings, Appearance moves toward Tinted. Frost is frosted glass, and Dark frost is frosted glass over a dark fill. It applies to the banner, the rows and Clear all at once.
- Open at Login.
- Updates: a daily check of the latest GitHub release, Check Now, and a Download link. The one request sends only the app name and version.
- Access: Full Disk Access state, a button to open that pane, and Check again.
- Native banners: a button to the Notifications pane.
- Test notification.

## The part macOS does not allow

There is no public API for reading another app's notifications. `UNUserNotificationCenter` only ever returns the caller's own. The app therefore reads the system store, `~/Library/Group Containers/group.com.apple.usernoted/db2/db`. Three consequences:

- **Full Disk Access is required.** Without it the store cannot even be listed. Settings says so, and offers the pane and a re-check. The grant belongs to the bundle identifier and the signing certificate. The bundle id is `com.goranimperator.ImperatorIsland`, so a copy built before the rename needs the grant once more, and Open at Login has to be switched on again. The old login item stays listed under System Settings, General, Login Items until you remove it.
- **The store is written a few seconds after the banner is drawn.** The island can therefore appear a few seconds after the notification was delivered, and a notification the sender withdraws inside that window never reaches it.
- **Turning notifications off does not work.** With Allow notifications off, macOS never delivers the notification, so there is nothing to read. To keep the island as the only place a notification appears, turn off Desktop for each app in Notifications and leave Allow notifications and Notification Center on.

The store carries text and a bundle identifier, nothing that names a row inside Mail, Messages or Logic. So a click raises the app that sent the notification: a running app is activated, a closed one is launched. Selecting the exact message inside the app is not something macOS offers a third party.

## Build

```sh
make bundle
open build/ImperatorIsland.app
```

The bundle is signed with a fixed identity, `Imperator Dev`, not ad hoc, and the identity is checked before the build starts. Full Disk Access is keyed to the bundle path plus the code requirement; an ad hoc requirement contains the cdhash, so every rebuild would look like a different app and drop the grant. Another identity name, for a machine without that certificate:

```sh
make bundle SIGN_IDENTITY="Apple Development: your name (TEAMID)"
```

`make desktop` puts a fresh copy on the Desktop. `make install` installs into `/Applications`, quitting a running copy first, and `make uninstall` removes it. The installed path never changes between builds, which is what keeps the Full Disk Access grant working.

Granting Full Disk Access, once: System Settings, Privacy and Security, Full Disk Access, `+`, choose `Imperator Island` in Applications (Shift Command G reaches `/Applications/Imperator Island.app`), switch it on, then press Check again in the app's Settings.

The toolchain is the newest of everything: macOS 27.2.1, Swift 6.4.2, `swift-tools-version` 6.4, `.macOS("27.2")` (which stamps `sdk 27.2` into the binary), Swift 6 language mode in every target, `defaultIsolation(MainActor.self)` for the app target, Observation instead of Combine, Swift Testing instead of XCTest. Check the stamp after a build:

```sh
otool -l build/ImperatorIsland.app/Contents/MacOS/ImperatorIsland | awk '/LC_BUILD_VERSION/,/^$/' | grep -E "minos|sdk"
```

Expect `minos 27.2` and `sdk 27.2`.

## Verification

```sh
swift test
```

The suite covers the store reader against a fixture database with the real schema, the plist decode, the queue and history rules, the layout and hit shapes, the gesture and monitor rules, the Clear all sequence and the delete transaction, the menu bar glyph, release version comparison and the one time settings migration. The live store is not read in tests: it needs Full Disk Access, which a test process has no business holding.

Probe flags drive the island without a mouse: `--samples` loads twenty made-up notifications in memory, `--gallery` opens a window with twenty banners, and `--probe-overlap`, `--probe-list`, `--probe-detail`, `--probe-morph` and `--probe-store` run one scenario and exit.

## Known limits

- Notifications are read, not intercepted. See above for latency and for why turning an app's notifications off silences the island too.
- The history lives in memory. The list keeps the last 20 shown entries until the app quits, and on launch it resumes from the last row it read, at most twenty rows back. A notification that lands while the app is closed is shown when it opens again.
- A record id is reused once the newest row has been removed, so the reader also asks for rows delivered after the last one it showed, not only for rows above the cursor.
- One read asks the store three questions on one snapshot: rows above the cursor, rows delivered after the last shown one, and which held rows are gone. If one of the last two fails, the read still delivers its page and the log names the failed query.
- Apps that put no text in a notification show only their name.
- A Focus mode silences the banner, not the record. macOS still writes the row and marks it not presented, and the island shows it anyway. The same flag is set on banners that were drawn, which is why it is not used as a filter.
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
| `Sources/IslandCore` | Queue rules, store reader, Clear all sequence, layout and hit shapes, gesture and monitor helpers, release version. Testable without a window server. |
| `Sources/ImperatorIslandApp` | AppKit and SwiftUI shell: island panel, status item, menu, settings, About, update check. |
| `Tests/IslandCoreTests` | Swift Testing suites for the core. |
| `Resources` | `Info.plist` and the app icon. |
| `GATES.md`, `NOTES.md` | Acceptance ledger and open problems. |

## License

MIT, see `LICENSE`.
