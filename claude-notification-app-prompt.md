# Prompt: build a native macOS app that shows Claude Code notifications

Give this file to the building LLM together with `claude-notification-app-brief.md` (reference facts). This file replaces the earlier web-stack version.

---

## Task

Build a native macOS menu bar app in Swift and SwiftUI. It receives live events from Claude Code sessions on a local HTTP port and shows them as a notification feed. It is a read-only observer and must never change what Claude Code does.

## Stack and constraints

- Language: Swift 6 (or the newest stable toolchain installed). UI: SwiftUI. Menu bar: `MenuBarExtra`.
- Deployment target: macOS 14 or later (so `@Observable` is available). Say so if you pick a different target and why.
- **No third-party dependencies.** HTTP receiver: `Network.framework` (`NWListener`) with a small hand-written HTTP/1.1 parser. No SwiftNIO, Vapor or Hummingbird.
- Project layout: a Swift Package with a library target for all logic (`NotifyCore`: event model, decoder, category mapping, dedupe, store, HTTP parsing, receiver) and an app target for the UI. `NotifyCore` must be testable with `swift test` without launching the app.
- Runs only on the owner's Mac, for personal use. Local or ad-hoc signing is fine, no notarization. State exactly which entitlements the app needs (for example `com.apple.security.network.server` if you enable App Sandbox, or say you leave the sandbox off).
- No cloud, no accounts, no paid services, no API keys.

## How events arrive

Claude Code HTTP hooks POST each event as JSON (`Content-Type: application/json`) to the app. The owner pastes the hooks into `~/.claude/settings.json`. Verified hook field names: `type`, `url`, `timeout`, `headers`, `allowedEnvVars`, `onFailure`. Generate this exact JSON in the README, with the port and token name the app really uses:

```json
{
  "hooks": {
    "Notification": [
      { "hooks": [ { "type": "http", "url": "http://127.0.0.1:47600/event", "timeout": 5, "headers": { "Authorization": "Bearer $NOTIFY_APP_TOKEN" }, "allowedEnvVars": ["NOTIFY_APP_TOKEN"], "onFailure": "continue" } ] }
    ],
    "Stop": [
      { "hooks": [ { "type": "http", "url": "http://127.0.0.1:47600/event", "timeout": 5, "headers": { "Authorization": "Bearer $NOTIFY_APP_TOKEN" }, "allowedEnvVars": ["NOTIFY_APP_TOKEN"], "onFailure": "continue" } ] }
    ],
    "StopFailure": [
      { "hooks": [ { "type": "http", "url": "http://127.0.0.1:47600/event", "timeout": 5, "headers": { "Authorization": "Bearer $NOTIFY_APP_TOKEN" }, "allowedEnvVars": ["NOTIFY_APP_TOKEN"], "onFailure": "continue" } ] }
    ],
    "PermissionRequest": [
      { "hooks": [ { "type": "http", "url": "http://127.0.0.1:47600/event", "timeout": 5, "headers": { "Authorization": "Bearer $NOTIFY_APP_TOKEN" }, "allowedEnvVars": ["NOTIFY_APP_TOKEN"], "onFailure": "continue" } ] }
    ]
  }
}
```

Event types to handle:

| `hook_event_name` | Extra fields | Show as |
|---|---|---|
| `Notification` | `message`, optional `title`, `notification_type` | by `notification_type` |
| `PermissionRequest` | `tool_name`, `tool_input`, optional `mcp_server`, optional `permission_suggestions` | "Needs approval", instant |
| `Stop` | `last_assistant_message`, `stop_hook_active`, `background_tasks`, `session_crons` | "Task complete" |
| `StopFailure` | `error`, optional `error_details`, optional `last_assistant_message` | "Error", with category |

Common fields on every event: `session_id`, `transcript_path`, `cwd`, `permission_mode`, `hook_event_name`, `prompt_id` (absent before the first user input).

All 14 `notification_type` values: `permission_prompt`, `idle_prompt`, `auth_success`, `auth_storage_failure`, `elicitation_dialog`, `elicitation_url_dialog`, `elicitation_complete`, `elicitation_response`, `agent_needs_input`, `agent_completed`, `quota_auto_resume_fired`, `quota_auto_resume_stale`, `quota_auto_resume_disabled`, `plugin_notification`.

`StopFailure.error` values: `rate_limit`, `authentication_failed`, `oauth_org_not_allowed`, `account_on_hold`, `billing_error`, `invalid_request`, `model_not_found`, `server_error`, `max_output_tokens`, `cloud_credential_error`, `unknown`.

Decode defensively. Use `Codable` with optional fields. An unknown `notification_type`, `error` value or extra field must never cause a decode failure or a dropped event. Show unknown values as a generic notification.

## Receiver rules (critical)

1. **Answer with an empty body only**, status `204` (or `200`). Per the hooks docs, a 2xx with an empty body means success with no decision. A 2xx with plain text is treated as an error. A JSON body is parsed as hook output and can approve or deny things.
2. **Never return decision fields.** The `PermissionRequest` hook can allow or deny a tool call on the user's behalf. This app must not. No response may ever contain `decision`, `permissionDecision` or anything similar. Add a test that fails if any response body is non-empty.
3. **Never block Claude Code.** Reply within milliseconds, then process the event. Never do work on the listener's connection queue that can stall a reply. The hook config uses `onFailure: "continue"` and a 5 second timeout.
4. **Bind to `127.0.0.1` only.** Set `requiredLocalEndpoint` to loopback, never `0.0.0.0` or `::`. Refuse to start otherwise.
5. **Authenticate every request** with `Authorization: Bearer <token>`. Compare in constant time. Wrong or missing token: `401`, nothing stored.
6. **Limit input:** reject bodies over 1 MB with `413`. Set read timeouts so a half-open connection cannot hold resources. Parse `Content-Length` strictly (reject negative, duplicate or non-numeric values). Support only `POST /event`, anything else gets `404` or `405`.
7. **Port in use:** the port is configurable (default `47600`). If it is taken, show a clear error in the menu bar popover. Do not crash and do not pick a random port silently.
8. **Payloads are secret.** `cwd`, `transcript_path`, `tool_input` and `last_assistant_message` can hold secrets. Do not write them to `print`, `os_log` at public level, or any file other than the event store. Truncate `tool_input` and `last_assistant_message` in the UI and let the user expand them.
9. **Payload text is untrusted.** Render with `Text(verbatim:)` so nothing is interpreted as Markdown or a link.
10. **Token storage:** keep the token in the Keychain. Show it once in a Settings view with a copy button. Never print it to logs.

## Behavior to reproduce from the desktop app

- Three user-facing categories: Permission request, Question, Task complete (plus Error). Each has its own level: `banner`, `badge` or `off`. Task complete has no `badge` level, only `banner` or `off`. Refuse to set it to `badge`.
- Delivery:
  - `banner`: a macOS notification via `UserNotifications` (`UNUserNotificationCenter`), plus a Dock badge.
  - `badge`: the Dock badge only (`NSApp.dockTile.badgeLabel`).
  - Optional attention cue: `NSApp.requestUserAttention(.informationalRequest)` (a Dock bounce), off by default.
  - Optional sound: system sound or none.
- Ask for notification permission on first launch. If it is denied, show that state in Settings with a button that opens System Settings. Do not fail silently.
- Show banners only when the app is not frontmost, matching the desktop app, which notifies only when it is in the background.
- Group by `session_id`. Show the project name, taken from the last path segment of `cwd`.
- Clicking a notification marks it read and opens the popover on that session. (Jumping into the Claude session is not possible from outside and is out of scope.)
- Observed behavior: `permission_prompt` notifications arrive only after the prompt has waited about 6 seconds, while `PermissionRequest` arrives immediately. If both arrive for the same request, show one entry. Deduplicate by `session_id` plus `tool_name` within a time window. Choose the window and state why.
- Persist the last 500 events as JSON in `~/Library/Application Support/<AppName>/`, written atomically. Load them on launch.
- Launch at login as an option, via `SMAppService.mainApp`.
- Accessibility: every control has a VoiceOver label, the feed is fully keyboard-operable, and no meaning is carried by color alone.

## Category mapping (interpretation, not verified against Anthropic's source)

| Category | Hook signal |
|---|---|
| Permission request | `PermissionRequest`, or `Notification` with `permission_prompt` |
| Question | `Notification` with `elicitation_dialog` or `agent_needs_input` |
| Task complete | `Stop`, or `Notification` with `agent_completed` |
| Error | `StopFailure` |

Keep this mapping in one editable table in `NotifyCore`, so the owner can change it without touching other files.

## Out of scope

- Reading or intercepting the desktop app's own OS banners. No API for that was found.
- Approving or denying anything.
- Cloud sync, phone push, Remote Control, iOS.

## Owner input needed (fill in, or the stated defaults apply)

- UI spec: screenshots of real banners and prompts, exact texts, icons, colors, popover layout, how a notification is dismissed, sound and badge behavior. Without it, use a plain native macOS look and say so.
- Minimum macOS version, if not 14.
- Which hook events to enable first.

## Owner notes (do not ignore)

- **Do not put the token as a literal in `settings.json`.** That file is backed up to a git repository. Use `$NOTIFY_APP_TOKEN` in the header as shown.
- **Unverified:** how `NOTIFY_APP_TOKEN` reaches the Claude Code process. GUI apps on macOS do not inherit shell variables. The README must describe a way to set it and the app must include a **"Send test event"** button plus a **"Waiting for first real event"** state, so the owner can see whether real events arrive.
- **Unverified:** whether Claude Code delivers hooks to a plain `http://127.0.0.1` URL. The end-to-end check below proves it. If delivery fails, report it and do not guess around it.

## Acceptance tests (the build is not done until these pass)

Run with `swift test` (core) and a documented manual end-to-end check.

1. `POST /event` with the right token and a sample `Notification` / `permission_prompt` payload creates an entry within 1 second. The response is empty with status 200 or 204.
2. Wrong or missing token gives `401` and stores nothing.
3. Body over 1 MB gives `413` and stores nothing.
4. `StopFailure` with `error: "rate_limit"` shows the rate limit category.
5. `Notification` with an unknown `notification_type`, and a payload with extra unknown fields, still creates a generic entry.
6. Two events with the same `session_id` appear in one session group.
7. Setting a category to `off` suppresses it. Setting Task complete to `badge` is refused.
8. A `PermissionRequest` and a `permission_prompt` for the same request inside the dedupe window produce one entry.
9. No response to any request ever has a non-empty body (test every status code path).
10. The receiver refuses to start if it would bind to anything except `127.0.0.1`.
11. Malformed requests (bad `Content-Length`, truncated body, wrong method, wrong path) get an error status and do not crash or hang the app.
12. Events survive an app restart (persistence round trip).
13. Manual end-to-end: with the hooks installed, a real permission prompt in a Claude Code session produces a notification. Report the result, including any failure.

## Deliverables

- The Swift package and app, building from the command line with `xcodebuild` or `swift build`, with the exact build and run commands in the README.
- README: setup, how to set `NOTIFY_APP_TOKEN`, the hook JSON to paste, entitlements used, known limits.
- The tests above.
- A short list of what is verified (you ran it and it passed) and what is assumed.
