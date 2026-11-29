# AGENTS.md

Project instructions for Freebuff. Loaded automatically at chat start, applies to every chat in this folder.

## The rules live in the global charter

The rules are not written here. They are not duplicated, because a copy would drift apart.

**Before the first reply in every chat, run this and apply what it returns:**

```bash
bash ~/.claude/hooks/session-charter.sh
```

Read `hookSpecificOutput.additionalContext` from the JSON. It holds Goran's standing rules for every session: caveman prose, unlazy work discipline, no self-initiated commits or pushes, anydoc first for documents, no inline shell comments, English file content in this repo, humanized deliverables, no em or en dashes, blocked access reported immediately, antislop for UI and copy, scan before installing skills, wrong-session guard, modern web platform first, `nrd` shorthand, README check before push, no HTML comments, Obscura first for browsing, and challenge him on unsound reasoning.

The long form is `~/.claude/CLAUDE.md`, which outranks the charter summary. Read it when a rule needs detail, not on every chat start.

If the script is missing or exits non-zero, say so in one line and load the same charter with `/skill:session-start`.

## Freebuff translations

Two charter rules name skills that are Claude Code plugins and do not resolve in Freebuff (`cloud_read_skill` returns not found for both): `caveman@caveman` and `ste80-humanizer@ste80-humanizer`. Apply these two translations instead. Everything else in the charter applies unchanged.

**Rule 1, caveman prose.** No `caveman` skill is loaded here, so the style spec is this paragraph. Terse: drop articles, conjunctions, filler, pleasantries, hedging; fragments fine; keep technical terms, code blocks, commands and error strings verbatim. Governs prose only, never code. There is no `/caveman lite|full|ultra` level switch in Freebuff; level stays full. Off only on "stop caveman" or "normal mode" in that conversation.

**Rule 7, written deliverables.** Load the `humanizer` skill for pass 1 and strip the AI tells (em dash overuse, rule of three, AI vocabulary, promotional padding, negative parallelisms, passive voice, filler). Pass 2 is written here, not by a skill: rewrite in short, one-idea, active-voice sentences, about 80 percent of the way to ASD-STE100, keeping his voice and every fact the draft carried. The dedicated `ste80-humanizer` plugin does both passes but is not loaded in Freebuff. For Swedish text run pass 1 only. Does not touch caveman chat or code.

## Known gaps in Freebuff

Facts, not rules. Charter rules 13 and 17 still name these, so expect the report under the blocked-access rule instead of a working tool.

- `modern-web-guidance` plugin is not loaded; the CLI still works via `npx modern-web-guidance@latest`.
- Obscura binary is installed at `~/.local/bin/obscura`, but its MCP server is not connected.
- `ponytail` plugin is not loaded, which matches its opt-in status anyway.
- Machine tools present: `anydoc`, `markitdown`, `skillscan`, `npx`.
