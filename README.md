<p align="center"><img src="docs/icon.png" width="128" alt="Imperator Island icon"></p>

<h1 align="center">Imperator Island</h1>

<p align="center">A macOS menu bar app that shows notifications from every app as an iPhone style banner under the menu bar, and takes you to the message or the app behind one when you click it.</p>

<p align="center">Requires macOS 27.3 or later on Apple silicon. Built and tested on macOS 27.3.</p>

<p align="center"><img src="docs/banner.png" width="404" alt="Notification banners: sender icon, headline, age and two lines of text, as Liquid Glass"></p>
<p align="center">Install at your own risk. The app is not notarized and carries no Apple Developer signature, so macOS cannot vouch for it. It is provided as is, with no warranty, under the MIT license.</p>

## Install

Download the zip from Releases, unpack it and move `Imperator Island.app` to `/Applications`. Gatekeeper blocks the first launch: open the app once, choose Done, then choose Open Anyway in System Settings, Privacy & Security. Or run `xattr -dr com.apple.quarantine "/Applications/Imperator Island.app"`.

## Permissions

- **Full Disk Access**, to read the notification store. See below for why there is no other way. Required.
- **Accessibility**, so a click opens the exact chat or message and not only the app, and so Clear all does not have to restart Notification Center. Optional: without it the app still opens, a link in the notification is still followed, and Clear all makes the widgets on the desktop go away for a moment.
- **Notifications**, asked once, and only when an update is found, to announce it.

The update check is the only network request the app makes. It asks GitHub for the latest release once a day, sends nothing but the app name and version, and can be switched off in Settings. Nothing you are notified about leaves the Mac.

Grant the two permissions after the first launch:

1. **Full Disk Access.** System Settings, Privacy & Security, Full Disk Access, `+`, choose `Imperator Island` in Applications (Shift Command G reaches `/Applications/Imperator Island.app`). On macOS 27.3, choose Bypass System Protections when the dialog asks, confirm each step and enter your password. macOS then quits the app, so open it again. A grant given before 27.3 stays.
2. **Accessibility.** On macOS 27.3 it is listed under Privacy & Security, System & App Protection Override. Add Imperator Island with `+`, choose Override System Protections, press OK on each line of the next dialog and then Allow.

Settings shows the state of both and a button to each page.

## Use

The banner appears by itself. Click it to open the sender, double click it for the list. Scroll down over the menu bar to open the list; scroll up to close it. Click the icon for the menu. The menu has Background, the same choice as in Settings, then Open at Login, Settings, About and Quit.

## What it does

1. macOS writes each delivered notification to a store on disk.
2. The app watches the files of that store, and reads whatever is new when macOS writes to them. A slower check every ten seconds catches a write it missed.
3. The banner fades in at 300 points wide and 10 points above its resting place, then grows to its full width of 356 points and drops into place. It shows the sending app's icon, a bold headline with its age, and up to two lines of text, with an ellipsis where the text runs out.
4. It collapses on its own after 1 to 5 seconds, set in Settings. The entry and the exit each take 0.30 s, and the exit is the entry in reverse. The hold starts once the banner has finished expanding.
5. A click on the banner opens the exact chat or message in the app that sent it. Without Accessibility, notifications that carry no link open only the app.

Notifications that arrive while one is showing queue up and each gets the full display time. Resting the pointer on the banner pauses the countdown, capped at ten seconds, so there is time to click it. While the screen is locked or asleep nothing is shown: the notifications wait, and follow when you are back.

| Gesture | Result |
|---|---|
| Click the banner | Opens the message or the sending app, island closes |
| Double click the banner | Opens the list |
| Scroll down | Opens the list from the banner. In the open list it scrolls the rows |
| Scroll up | Dismisses the banner. In the open list it only scrolls and never closes it |
| Click elsewhere | Dismisses the banner or the list |
| Escape | Closes the list. A banner never takes the keyboard from the app you are typing in |
| Swipe a row left, two fingers or a drag | In the open list: the row gets narrower and a Clear pill grows beside it. The row follows the fingers. Let go with the row 60 % across and it clears; a fast swipe clears too, when its coast would carry the row that far. Let go sooner and Clear stays open, and a swipe right closes it |

A list stays open until you click outside, press Escape or scroll up in the menu bar.

## The menu bar icon

| Gesture | Result |
|---|---|
| Click, with either button | The menu, at once |
| Scroll down, over the icon or anywhere in the menu bar | The notification list |
| Scroll up | Closes the open list. A single banner is left alone |

There is no per app switch. System Settings decides which apps may send notifications, and the store only holds what it delivered, so a second list inside this app could only drift from that decision.

## The notification list

The list shows what is queued and what the island has already shown. Each row is a headline and one line of text. It keeps the last 20 shown entries, in the order they arrived, so the gesture has something to open after a banner has collapsed. An entry stays when its notification is cleared in Notification Center, and goes when its app comes to the front. Opening an entry opens its app and drops the entry; Clear all drops everything at once. Swipe a row left to clear that one row: it leaves the list and the history, and the notification stays in Notification Center, which only Clear all empties. The row clears when you let go 60 % across, or when a fast swipe would coast it that far. Closing the list does not replay the entries as banners. With nothing to show it opens as `No notifications` in a glass island the size of a row, with no Clear all button. Without Full Disk Access it says that instead, and a click opens Settings.

Every banner and row is real Liquid Glass, 356 points wide, in the background chosen in Settings. What is specific to this app:

- The window's top edge is the menu bar's lower edge, and the list is cut there. The first row sits 11 points below it.
- The list is as tall as the Max notifications in list setting, or as its rows if they are fewer, and scrolls past that. Rows fade out in the 12 points above Clear all, which floats over the bottom of the list.
- The island answers two private AppKit questions (`_hasActiveAppearance`, `_hasActiveAppearanceIgnoringKeyFocus`) so its glass stays lit with another app in front. If a macOS update stops AppKit asking, the glass looks frosted and nothing else breaks.

## Clear all

The Clear all button in the list clears at once, with no question first, and it cannot be undone. It clears the whole notification centre, not just the rows the island is holding.

The queue empties first, and the app's own delivered notifications are removed. Then the island clears Notification Center in one of two ways. Neither runs on the main thread.

1. **With Notification Center's own Clear All button.** The island opens the panel past the edge of the screen, presses the button and closes the panel again. Nothing restarts, and the widgets on the desktop stay where they are. The button takes only notifications that Notification Center has shown before, so the panel opens twice when there are new ones. It also leaves alerts, which stay in Notification Center until you answer them. For those the island chooses Clear All Notifications in the panel's menu, and that menu shows at the edge of the screen for a moment. All of it takes one to two seconds. The clock in the menu bar lights up meanwhile, and what you type goes to Notification Center until the panel closes. If you have Notification Center open, it closes first. If a banner of macOS is on screen, the island waits for it to go, for up to six seconds. This way needs Accessibility.
2. **By a restart.** This is what happens when Accessibility is off, when an alert or a banner of macOS stays on screen, or when the first way fails. The notification daemon is stopped, the rows in its store are deleted in one transaction, and the daemon and Notification Center are started again. Notification Center also draws the widgets on the desktop, so they go away for a moment. If the rows cannot be deleted, all of them stay. The reader's cursor resets, so the next notification is shown instead of skipped. Two seconds later the store is read back. If a step failed, or rows are still there, the list says "Clear failed" with the reason, and an empty list has a Try again button.

## Settings

One page, no tabs, in four sections.

- **Display.**
  - Background: Glass (default), Dark glass, Frost or Dark frost. Glass is clear Liquid Glass, tinted darker as the Liquid Glass slider in System Settings, Appearance moves toward Tinted. Dark glass is the same clear glass with a thin black fill under it and does not follow the slider. Frost is frosted glass, and Dark frost is frosted glass over a darker fill. It applies to the banner, the rows and Clear all at once.
  - Keep on screen in seconds: 1, 2, 3, 4 or 5.
  - Max notifications in list: 4, 6, 8, 10 or 12 (default 8). A change applies the next time the list opens.
- **General.** Open at Login, the same login item as the switch in the menu bar panel.
- **Setup.**
  - Try it: a test notification.
  - Access: the state of Full Disk Access and Accessibility. While one is off, Settings shows how to switch it on, with a button to it.
  - Native banners: how to stop the macOS banners, with a button to the Notifications pane.
- **Updates.** A daily check of the latest GitHub release, on by default and switched off here, Check Now, and a Download link. The one request sends only the app name and version.

The menu bar panel holds the Background choices, with Open at Login, Settings, About and Quit at the bottom. It closes on a second click on the icon, a click outside it, Escape, or when another app comes to the front.

## The part macOS does not allow

There is no public API for reading another app's notifications. `UNUserNotificationCenter` only ever returns the caller's own. The app therefore reads the system store, `~/Library/Group Containers/group.com.apple.usernoted/db2/db`. Three consequences:

- **Full Disk Access is required.** Without it the store cannot even be listed. Settings says so, and offers a button to Privacy & Security and a re-check. The grant belongs to the bundle identifier (`com.goranimperator.ImperatorIsland`) and the signing certificate, so an update signed with the same certificate keeps it.
- **The store is written a few seconds after the banner is drawn.** The island can therefore appear a few seconds after the notification was delivered, and a notification the sender withdraws inside that window never reaches it.
- **Turning notifications off does not work.** With Allow notifications off, macOS never delivers the notification, so there is nothing to read. To keep the island as the only place a notification appears, turn on Do Not Disturb, or turn off Desktop for each app in Notifications. Leave Allow notifications and Notification Center on.

macOS hands a click on its own banner to the sending app, together with data that only that app can read. Only Notification Center may ask for that. The island therefore tries three ways, in this order:

1. **A link in the notification.** Messages, Mail, chats and sessions in Claude, and any app that sets a click link of its own.
2. **The same notification in Notification Center.** The island opens the panel past the edge of the screen, presses the notification there and closes the panel again. macOS then does what it does for its own banners, so this works for every app, open or closed. It needs Accessibility. The clock in the menu bar lights up for a moment.
3. **The app itself.** When the notification is no longer in Notification Center, or Accessibility is off.

## Build

You need macOS 27.3, Xcode 27.3 and a code signing identity.

```sh
make bundle SIGN_IDENTITY="Imperator Dev"
open build/ImperatorIsland.app
```

`Imperator Dev` is the author's self-signed certificate, so on another machine name your own. Make one in Keychain Access: Certificate Assistant, Create a Certificate, Identity Type Self Signed Root, Certificate Type Code Signing. Any code signing identity works, an Apple Development one too:

```sh
make bundle SIGN_IDENTITY="Apple Development: your name (TEAMID)"
```

The identity is checked before the build starts. Full Disk Access is keyed to the bundle path plus the code requirement. An ad hoc requirement contains the cdhash, so every rebuild would look like a different app and drop the grant. `SIGN_IDENTITY=-` signs ad hoc anyway, for a build that only has to run, and you grant Full Disk Access again after each rebuild. The app has the hardened runtime, so no other program can load code into it and borrow its access.

`make desktop` puts a fresh copy on the Desktop. `make install` installs into `/Applications`, quitting a running copy first, and `make uninstall` removes it. The installed path never changes between builds, which is what keeps the Full Disk Access grant working.

The toolchain is the newest of everything: macOS 27.3, Xcode 27.3, Swift 6.4.4, `swift-tools-version` 6.4, Swift 6 language mode and the approachable concurrency settings of a new Xcode 27 project in every target, `defaultIsolation(MainActor.self)` for the app target, Observation instead of Combine, Swift Testing instead of XCTest. The app runs on macOS 27.3 or later, and `make bundle` stamps it with the installed SDK, which decides how AppKit draws its controls. Check the stamp after a build:

```sh
otool -l build/ImperatorIsland.app/Contents/MacOS/ImperatorIsland | awk '/LC_BUILD_VERSION/,/^$/' | grep -E "minos|sdk"
```

Expect `minos 27.3` and `sdk 27.3`.

## Verification

```sh
swift test
```

The core suite reads a fixture database with the real schema. It covers what the reader decides after each read, the plist decode, the queue and history rules, the layout and hit shapes, and what a change asks of the window. It also covers the gesture and monitor rules, the Clear all sequence and the delete transaction, the menu bar glyph, and the answers of the update check. A smaller suite covers what the app does without a window: the trackpad swipe, Reduce Motion, Open at Login, a click on a row, which way Clear all takes and how it ends, what VoiceOver finds and says, and the app icons. The store is read into memory, never copied to disk, and a test compares that reading with SQLite's own. The live store is not read in tests: it needs Full Disk Access, which a test process has no business holding.

Probe flags drive the island without a mouse. They exist only in a build made with `make bundle PROBES=1`, never in a release: `--samples` loads twenty made-up notifications in memory (`--samples 10` loads ten), `--gallery` opens a window with twenty banners, `--settings` opens Settings, `--panel` opens the menu bar panel, and `--probe-overlap`, `--probe-list`, `--probe-rows`, `--probe-morph`, `--probe-store` and `--probe-pill-height` run one scenario and exit. `--probe-swipe` holds four rows in four swipe states, `--probe-swipe-live` reports where the rows are and how far each is swiped, and `--probe-clear-row` clears the second row as a full swipe does. `--probe-press` takes the sender's bundle identifier, its name and the notification's id in Notification Center, opens that notification the way a click does, and exits. `--probe-clear` clears the real Notification Center, so use it with care.

## Known limits

- Notifications are read, not intercepted. See above for latency and for why turning an app's notifications off silences the island too.
- The history lives in memory, so it is gone when the app quits. On launch the app resumes from the last notification it read, at most twenty rows back. A notification that lands while the app is closed is shown when it opens again.
- A record id is reused once the newest row has been removed, so the reader also asks for rows delivered after the last one it read, not only for rows above the cursor. It keeps that time between runs. When the newest rows are gone, the cursor follows the store down. Rows that a restarted daemon writes back are then told apart by their id and delivery time.
- One read asks the store three questions on one snapshot: rows above the cursor, rows delivered after the last shown one, and which held rows are gone. If one of the last two fails, the read still delivers its page and the log names the failed query.
- A notification without any text is not shown.
- A Focus mode silences the banner, not the record. macOS still writes the row and marks it not presented, and the island shows it anyway. The same flag is set on banners that were drawn, which is why it is not used as a filter.
- The exact click and the quiet Clear all depend on how Notification Center is built, which is undocumented. If a macOS update changes it, a click opens the app instead and Clear all restarts Notification Center. The log says why, in the categories `open` and `notifications`.
- While Notification Center is already open, or another banner of macOS is on screen, a click does not open Notification Center: it presses the notification if it is there, and otherwise opens the app. While Clear all is running, a click stays out of Notification Center too: it follows the link in the notification, or opens the app.
- Clear all also takes a notification that arrives just before or during it. macOS writes the store a few seconds after a notification arrives, so the island never shows one that is cleared before that.
- The store format is undocumented. The parser accepts the known shapes and drops a record it cannot read rather than stalling the stream.

## Release

```sh
make dist VERSION=x.y.z
make release VERSION=x.y.z
```

Both run the tests first, and refuse an ad hoc signature and a build with the probe flags. `dist` builds a zip for Apple silicon in `dist/` and touches nothing in git. `release` bumps the version, commits, tags, pushes and publishes the GitHub release. It needs the [GitHub CLI](https://cli.github.com) signed in, and everything is checked before anything changes: no uncommitted changes and no untracked file in `Sources` or `Resources`, the branch `main`, a version `x.y.z` or `x.y.z.w` newer than the last tag, and neither the tag nor the release already there. The `check-version` and `release` targets live in `imperator.mk`, the release part every Imperator app shares. Tags are `v` plus the version (`v1.0.0`, or `v1.0.0.1` for a small fix).

## Layout

| Path | What it holds |
|---|---|
| `Sources/IslandCore` | Queue rules, store reader, Clear all sequence, layout and hit shapes, window decisions, gesture and monitor helpers, release version and update answer. Testable without a window server. |
| `Sources/ImperatorIslandApp` | AppKit and SwiftUI shell: island panel, status item, menu, settings, About, update check. |
| `Tests/IslandCoreTests` | Swift Testing suites for the core. |
| `Tests/ImperatorIslandAppTests` | Suites for the parts of the app that need no window. |
| `Resources` | `Info.plist` and the app icon. |
| `imperator.mk` | The release targets every Imperator app shares, copied from the brandbook. |

## License

MIT, see `LICENSE`.
