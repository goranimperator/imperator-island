# Gates: ImperatorIsland

Acceptance ledger. A gate is met only when its CHECK exits zero AND its EXPECT matches.

## G1 Core builds under Swift 6 mode

- CHECK: `swift build --target IslandCore 2>&1 | tail -5`
- EXPECT: `Build complete`

## G2 App builds under Swift 6 mode

- CHECK: `swift build 2>&1 | tail -5`
- EXPECT: `Build complete`

## G3 All tests pass

- CHECK: `swift test 2>&1 | tail -3`
- EXPECT: `Test run with 85 tests in 13 suites passed`

## G4 The binary is stamped with the newest SDK

- CHECK: `make bundle >/dev/null && otool -l build/ImperatorIsland.app/Contents/MacOS/ImperatorIsland | awk '/LC_BUILD_VERSION/,/^$/' | grep -E "minos|sdk"`
- EXPECT: `minos 27.2` and `sdk 27.2`

## G5 Store reader handles cursor, dates and the presented filter

- CHECK: `swift test --filter NotificationDatabaseTests 2>&1 | tail -3`
- EXPECT: `Suite "Notification store reader" passed`

## G6 Plist decode accepts the shapes macOS writes

- CHECK: `swift test --filter NotificationPayloadTests 2>&1 | tail -3`
- EXPECT: `Suite "Notification payload" passed`

## G7 Swipe directions survive natural scrolling

- CHECK: `swift test --filter IslandSwipeTests 2>&1 | tail -3`
- EXPECT: `Suite "Island swipe" passed`
- NOTE: this is the direction math only, not the gesture. Swiping down on the menu bar icon does not open the list in any build so far, and no gate covers it. See NOTES.md.

## G9 The bundle carries a stable signing requirement

- CHECK: `make bundle >/dev/null 2>&1 && codesign -d -r- build/ImperatorIsland.app 2>&1 | tail -1`
- EXPECT: `certificate root = H"f394c3059a435c4f752407070287777ab3d9d654"`
- WHY: the requirement names the certificate, not the cdhash, so a Full Disk Access grant keyed to it survives a rebuild. An ad-hoc signature would print `cdhash H"..."` and lose the grant on every build.

## G8 Manual end to end: a real notification reaches the island

- MANUAL: grant Full Disk Access to `build/ImperatorIsland.app`, send a message to yourself in Messages, confirm the pill shows the app icon, the title and the summary, collapses after the chosen seconds, and that clicking it raises Messages.

## ABANDONED

None.
