# CLAUDE.md

Imperator Island: a menu bar app that reads the macOS notification store and shows each notification as a pill that grows out of the menu bar. Design direction is `../imperator-apps-brandbook/BRANDBOOK.md`. Gates: `GATES.md`. Open problems: `NOTES.md`.

## Commands

```bash
swift build
swift test
make bundle
node ~/.claude/skills/unlazy/scripts/gate-check.mjs --status GATES.md
```

`make bundle` signs `build/ImperatorIsland.app` with the "Imperator Dev" identity. Probe flags (`--probe-overlap`, `--probe-list`, `--probe-detail`, `--probe-morph`, `--probe-store`, `--probe-pill-height`, `--samples`) drive the island without a mouse. `--samples` loads twenty made-up notifications in memory, and `--gallery` opens a window with twenty banners. `--probe-clear` clears the real Notification Center: never run it in a session.

## Layout

- `Sources/IslandCore`: everything testable without a window server. `IslandQueue` holds the queue, history and held arrivals; `NotificationDatabase` reads the store through one snapshot per read; `NotificationCenterReset` is the Clear all sequence; `ScrollGesture`, `MonitorScope`, `ReleaseVersion`, `SettingsMigration`.
- `Sources/ImperatorIslandApp`: AppKit and SwiftUI shell. `IslandModel` mirrors `IslandQueue`; `IslandController` owns the panel; `StatusItemController` owns the icon and menu bar gestures.

## Rules

- Bundle id is `com.goranimperator.ImperatorIsland`, also the log subsystem (`AppIdentity`). The old `com.goran.ImperatorIsland` lives only in `DefaultsMigration.swift`.
- Never `make install` from a session: the Full Disk Access grant belongs to the installed copy.
- Never run Clear all, `--probe-clear`, `killall usernoted` or `deleteAllRecords` against the real store. Test the store on fixtures.
- Every global event monitor lives in a `MonitorScope` that exists only while the island is on screen, except the menu bar press and scroll monitors, which are how the list opens.
- Never `git commit` or `git push` unless Goran says so in that message.
- English only in files, comments and UI. No em dashes or en dashes anywhere.
- Never use bare `Color.accentColor`; always `AppColors.brand`.
