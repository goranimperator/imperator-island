# Claudius Island

A menu bar app for macOS that turns Claude Code notifications into a Dynamic Island style panel at the top of the screen, and lets you answer permission requests without leaving the app you are in.

## What it does

Claude Code sends hook events to a local HTTP receiver. The island stays hidden until one arrives, then opens in three steps:

1. A request arrives from Claude.
2. The island expands from nothing into a small black pill that names the request type and the project.
3. Clicking the pill expands it to 300 points wide with the full detail and the actions.
4. Approving or denying answers Claude over the same hook connection. Claude never becomes the active app, and a fullscreen space is not left.

When Claude Desktop is the frontmost app, events that need no answer (a finished task, an error, a plain notification) do not open the island and post no system notification, because Claude's own window already shows them. Permission requests and questions always open it: the hook is holding the connection and Claude cannot continue without a decision.

Request types:

| Type | Source | Actions |
|---|---|---|
| Needs approval | `PermissionRequest` hook | Allow, Deny |
| Question | `PermissionRequest` for `AskUserQuestion` | One button per option, plus Skip |
| Task complete | `Stop` hook | Dismiss |
| Error | `StopFailure` hook | Dismiss |

## Build and run

```sh
make bundle
open build/ClaudiusIsland.app
```

To put a fresh copy on the Desktop as `Claudius Island.app`:

```sh
make desktop
```

The app is a menu bar item with a USB-C glyph. Quit is in that menu. It has no Dock icon (`LSUIElement`).

## Install the hooks

The app writes its token to `~/Library/Application Support/ClaudiusIsland/token` with mode `600`. The hook reads the token from that file, so the token is never stored in `settings.json`, which you keep in git.

1. In the app menu, open Settings and press **Save hook script**. That writes `~/.claude/hooks/claudius-island.sh` with mode `755`.
2. Press **Copy hook JSON** and merge it into the `hooks` object in `~/.claude/settings.json`.
3. Restart the Claude Code session so the hooks are read.

The JSON uses `type: "command"` rather than `type: "http"`. Reason: an `http` hook with `allowedEnvVars` needs `NOTIFY_APP_TOKEN` in the Claude Code process environment, and a GUI launched app on macOS does not inherit shell variables. The script reads the token from a file instead, which removes that failure mode entirely.

The `PermissionRequest` timeout is 600 seconds because the connection is held open while you decide. Lower it if you want Claude to fall back to its own prompt sooner.

## Verification

```sh
swift test
```

43 tests, including live loopback HTTP:

- parser, strict `Content-Length`, oversized body, transfer encoding rejection
- constant time token compare, missing and wrong token give 401 and store nothing
- non decision paths always answer with an empty body and status 204
- a `PermissionRequest` is held open, and returns the documented JSON only after a decision
- no decision within the timeout gives an empty 204, which leaves Claude's normal prompt in place
- the receiver refuses to start on anything but loopback
- category mapping for all four signals, unknown types, unknown fields, wrongly typed fields
- dedupe of `PermissionRequest` plus `permission_prompt`, store round trip, question parsing, template icon

## Decisions that differ from the brief

- **Interactive.** The brief defines a read-only observer and forbids any decision payload. You chose the opposite for permission requests, so the island returns `hookSpecificOutput.decision.behavior` of `allow` or `deny`. That is the documented `PermissionRequest` output shape. Nothing else is ever written to the wire.
- **Answering a question.** `AskUserQuestion` has no answer channel in hooks. The island sends a `deny` whose `message` carries the chosen option, which makes the model read the answer and continue. The cost is one denied tool call in the transcript.
- **No Dock badge.** The brief asks for badges, but a menu bar app with `LSUIElement` has no Dock tile to badge. Category levels are therefore banner or off, not a badge.
- **No `notification_type` timing experiments.** Both `PermissionRequest` and `permission_prompt` are shown, deduplicated within 8 seconds per session and tool name. 8 seconds covers the observed 6 second gap and still lets a genuinely new request through.

## Animation

The island geometry is driven by a spring integrator at 120 Hz, stiffness 320, damping 26, which is a response of about 0.36 s with 0.80 damping. Content transitions use the same spring, so the window and its contents move as one object. Matching Apple's island exactly is not verifiable without their source; these parameters reproduce the shape of the motion, not a bit exact copy.

## Known limits

- Only Claude Code sessions in the Claude Desktop app emit hooks. Plain chat in `Claude.app` has no hook channel.
- The island cannot jump into the Claude session, because that is not possible from outside the app.
- `tool_input` and `last_assistant_message` can contain secrets. They are stored only in `~/Library/Application Support/ClaudiusIsland/events.json` and are never logged.
- The token lives only in the token file the hook script reads. A Keychain copy was removed because reading it could block the launching thread.
