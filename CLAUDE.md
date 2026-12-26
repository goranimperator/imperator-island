# CLAUDE.md

Imperator Island: a menu bar app that reads the macOS notification store and shows each notification as a pill that grows out of the menu bar.

## Commands

```
swift build
swift test
make bundle
make bundle PROBES=1
```

`make bundle` signs `build/ImperatorIsland.app` with the identity named by `SIGN_IDENTITY` (default "Imperator Dev"; `-` signs ad hoc). A normal build has no probe code. `make bundle PROBES=1` compiles in the probe flags (`--probe-overlap`, `--probe-list`, `--probe-rows`, `--probe-morph`, `--probe-store`, `--probe-pill-height`, `--probe-press`, `--probe-swipe`, `--probe-swipe-live`, `--probe-clear-row`, `--probe-clear`) and `--samples`, `--gallery`, `--settings` and `--panel`, which drive the island without a mouse. `--samples` loads twenty made-up notifications in memory (`--samples 10` loads ten), `--gallery` opens a window with twenty banners, `--settings` opens the Settings window, and `--panel` opens the menu bar panel. `--probe-clear` clears the real Notification Center: never run it in a session.

## Release

```
make dist VERSION=x.y.z
make release VERSION=x.y.z
```

Both first run `ship-check` in the Makefile, which refuses `PROBES` and an ad hoc signature, and then the tests. `check-version` and `release` come from `imperator.mk`, the release part every Imperator app shares, copied from the brandbook (`docs/drafts/templates/imperator.mk` in `imperator-apps-brandbook`); change it there, not here. It needs `gh` signed in and refuses uncommitted changes, an untracked file in `Sources` or `Resources`, a branch other than `main`, a version that is not `x.y.z` or `x.y.z.w` or not newer than the last tag, and a tag or release that already exists. `CFBundleVersion` is the commit count INCLUDING the release commit (`RELEASE_BUILD_NUMBER` in `imperator.mk`). `NOTES` in the Makefile is the text of this release's notes: rewrite it for each release. `NOTES="..."` on the command line replaces it, and the Gatekeeper sentences (`GATEKEEPER`) always follow it (`RELEASE_NOTES`). Release only on Goran's word.

## Layout

- `Sources/IslandCore`: everything testable without a window server. `IslandQueue` holds the queue, history and held arrivals; `IslandReaction` says what a change asks of the window (close, ignore, present, morph); `StoreReader` decides what each read means (position, stale rows, health, when to read again), with the clock and the saved position passed in; `NotificationDatabase` reads the store through one snapshot per read and keeps the last whole copy of `db` in `StoreImageCache`; `StoreFileWatcher` reports writes to the store files; `WatcherPolicy` holds the reader's pacing and the `VanishedGuard`; `NotificationLink` finds the link a click opens; `NotificationCenterRows` finds the row to press in Notification Center; `NotificationCenterSweep` decides each step of Clear all in Notification Center's own panel, and `NotificationCenterReset` is the restart that Clear all falls back to; `ReleaseLink` validates what the update check trusts, and `ReleaseAnswer` says what GitHub's answer means; `RowSwipe` and `SwipeAxisLock` are the rules of the row swipe (follow the finger one to one, clear at 60 % or when a fast swipe would coast there, otherwise snap on release, one axis per trackpad gesture); `ScrollGesture`, `MonitorScope`, `ReleaseVersion`.
- `Sources/ImperatorIslandApp`: AppKit and SwiftUI shell. `IslandModel` mirrors `IslandQueue`; `NotificationWatcher` runs `StoreReader` on its own queue and hands each outcome to the main actor once; `IslandController` owns the panel (its countdown and pointer handling live in `IslandController+Countdown.swift` and `IslandController+Pointer.swift`); `StatusItemController` owns the icon and menu bar gestures; `ScreenPresence` holds banners while the screen is locked; `NotificationCenterPanel` opens Notification Center out of sight, `NotificationCenterPress` presses a notification in it and `NotificationCenterClearer` clears it with its own Clear All button, and with its Clear Notifications menu when an alert is there (a restart of Notification Center makes the desktop widgets blink, and closing rows one by one starts apps that were quit); `RowSwipeState` is one row's swipe as the view reads it and `RowSwipeInput` turns two finger scroll events into swipes (the panel offers it every scroll event before any view sees one); `ScreenGeometry` and `SystemSettings` are the shared screen and Settings-pane helpers; `Probes.swift` exists only in a `PROBES=1` build.
- `Tests/IslandCoreTests` and `Tests/ImperatorIslandAppTests`: the app target is tested through `@testable import ImperatorIslandApp`. No test touches the real store, the login item or a window.

## Liquid Glass

- The island answers two private AppKit questions on the panel (`_hasActiveAppearance`, `_hasActiveAppearanceIgnoringKeyFocus`, overridden in `IslandPanel`), so its glass stays lit with another app in front. If AppKit stops asking them after a macOS update, the glass turns frosted without any error: look at the banner with another app in front after each update.
- The choice is Settings, Background (`islandBackground`, `IslandBackground`, default `glass`). `BannerGlass` applies it to the banner, the rows, the empty list and Clear all. Glass is `.clear` with a black tint that follows the system Liquid Glass slider (`NSGlassTintAmount`, tint 0.15 to 0.6). Dark glass is `.clear` under a thin black fill. Frost is `.regular`. Dark frost is `.regular` under a darker fill. The fill is drawn by SwiftUI inside the shape, because glass ignores a mask.
- The list is outside any `GlassEffectContainer`, so each row fades by its own opacity (`EdgeFadeRow`). `EdgeFadeRow` also builds a row only once the view has nearly reached it or has scrolled past it. VoiceOver meets a row as `SpokenRow`, an element behind the row and outside that fade, because SwiftUI leaves a view at opacity 0 out of what VoiceOver finds. Do not replace the `VStack` with a `LazyVStack`: it draws no rows at all when many go at once from a list that is scrolled to its end. The single banner is inside one, flattened with `compositingGroup`.
- The list window's top edge is the menu bar's lower edge (`ScreenGeometry.menuBarHeight(of:)`, from `visibleFrame`, not `NSStatusBar.system.thickness`).

## Rules

- Bundle id is `com.goranimperator.ImperatorIsland`, also the log subsystem (`AppIdentity`).
- Never `make install` from a session: the Full Disk Access grant belongs to the installed copy.
- Never run Clear all, `--probe-clear`, `killall usernoted` or `deleteAllRecords` against the real store. Test the store on fixtures. The Clear All button and the Clear Notifications menu in Notification Center do the same to the owner's notifications: a test may use them only when every row there comes from a test app.
- Every global event monitor lives in a `MonitorScope` that exists only while the island is on screen, except the menu bar scroll monitors, which are how the list opens, and the click monitor of `MenuBarPanel`, which lives only while the menu bar panel is open: the panel closes when the app goes to the back. `MenuBarPanel.swift` is the brandbook's class copied byte for byte (6.1), so a method Island does not call, such as `layoutChanged()`, stays.
- Never `git commit` or `git push` unless the owner says so in that message.
- English only in files, comments and UI. No em dashes or en dashes anywhere.
- Never use bare `Color.accentColor`; always `AppColors.brand`.
- Probe code goes in `Probes.swift` or behind `#if PROBES`, never into a normal build.
