# CLAUDE.md

Imperator Island: a menu bar app that reads the macOS notification store and shows each notification as a pill that grows out of the menu bar. Design direction is `../imperator-apps-brandbook/BRANDBOOK.md`. Gates: `GATES.md`. Open problems: `NOTES.md`.

## Commands

```bash
swift build
swift test
make bundle
node ~/.claude/skills/unlazy/scripts/gate-check.mjs --status GATES.md
```

`make bundle` signs `build/ImperatorIsland.app` with the "Imperator Dev" identity. Probe flags (`--probe-overlap`, `--probe-list`, `--probe-rows`, `--probe-morph`, `--probe-store`, `--probe-pill-height`, `--samples`) drive the island without a mouse. `--samples` loads twenty made-up notifications in memory, and `--gallery` opens a window with twenty banners, and `--settings` opens the Settings window. `--probe-clear` clears the real Notification Center: never run it in a session.

## Layout

- `Sources/IslandCore`: everything testable without a window server. `IslandQueue` holds the queue, history and held arrivals; `NotificationDatabase` reads the store through one snapshot per read; `StoreFileWatcher` reports writes to the store files; `NotificationLink` finds the link a click opens; `NotificationCenterRows` finds the row to press in Notification Center; `NotificationCenterReset` is the Clear all sequence; `ScrollGesture`, `MonitorScope`, `ReleaseVersion`, `SettingsMigration`.
- `Sources/ImperatorIslandApp`: AppKit and SwiftUI shell. `IslandModel` mirrors `IslandQueue`; `IslandController` owns the panel; `StatusItemController` owns the icon and menu bar gestures; `ScreenPresence` holds banners while the screen is locked; `NotificationCenterPress` presses a notification in Notification Center out of sight.

## Liquid Glass

The rules for the glass are BrandBook section 24, not repeated here: the two private selectors on the panel (24.2, `IslandPanel` overrides them), Glass, Frost and Dark frost and the `NSGlassTintAmount` mapping (24.3), opacity, masks and `GlassEffectContainer` (24.4), the overlay window (24.5), and how to re-measure (24.6). What is specific to this app:

- The choice is Settings, Background (`islandBackground`, `IslandBackground`, default `glass`). `BannerGlass` applies it to the banner, the rows, the empty list and Clear all.
- The list is outside any `GlassEffectContainer`, so each row fades by its own opacity (`EdgeFadeRow`). The single banner is inside one, flattened with `compositingGroup`.
- The list window's top edge is the menu bar's lower edge (`IslandController.menuBarHeight(of:)`, from `visibleFrame`, not `NSStatusBar.system.thickness`).
- After each macOS update, look at the banner with another app in front: if AppKit stops asking the private selectors, the glass turns frosted without any error.

## Rules

- Bundle id is `com.goranimperator.ImperatorIsland`, also the log subsystem (`AppIdentity`). The old `com.goran.ImperatorIsland` lives only in `DefaultsMigration.swift`.
- Never `make install` from a session: the Full Disk Access grant belongs to the installed copy.
- Never run Clear all, `--probe-clear`, `killall usernoted` or `deleteAllRecords` against the real store. Test the store on fixtures.
- Every global event monitor lives in a `MonitorScope` that exists only while the island is on screen, except the menu bar scroll monitors, which are how the list opens.
- Never `git commit` or `git push` unless Goran says so in that message.
- English only in files, comments and UI. No em dashes or en dashes anywhere.
- Never use bare `Color.accentColor`; always `AppColors.brand`.
