# Gates: ClaudiusIsland

Acceptance ledger. A gate is met only when its CHECK exits zero AND its EXPECT matches.

## G1 Core builds

- CHECK: `swift build --target NotifyCore 2>&1 | tail -5`
- EXPECT: `Build complete`

## G2 App builds

- CHECK: `swift build 2>&1 | tail -5`
- EXPECT: `Build complete`

## G3 Core tests pass

- CHECK: `swift test 2>&1 | tail -20`
- EXPECT: `Executed 0 failures`

## G4 Receiver answers permission decisions with the documented schema

- CHECK: `swift test --filter HookResponseTests 2>&1 | tail -5`
- EXPECT: `Executed 0 failures`

## G5 Loopback only

- CHECK: `swift test --filter ReceiverTests 2>&1 | tail -5`
- EXPECT: `Executed 0 failures`

## G6 App bundle assembles

- CHECK: `make bundle 2>&1 | tail -3`
- EXPECT: `ClaudiusIsland.app`

## G7 Menu bar icon renders as a template image

- CHECK: `make icon-check 2>&1 | tail -2`
- EXPECT: `icon ok`

## G8 Manual end to end: real permission prompt reaches the island

- MANUAL: install the hook script, run a Claude Code session, trigger a Bash permission prompt, confirm the island expands, click Allow, confirm the tool runs and the transcript says the hook allowed it.

## ABANDONED

None.
