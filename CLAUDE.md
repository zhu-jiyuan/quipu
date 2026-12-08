# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

A local to-do app that recreates Microsoft To Do's behaviour (My Day + suggestions, smart lists,
steps, reminders, repeats, natural-language dates). Written from scratch: never copy Microsoft code,
images, sounds or string tables. `docs/FINDINGS.md` records what behaviour was inferred from the original
and which rules are judgement calls; check it before changing core behaviour, and update it when a
behaviour decision changes.

The repo is a colocated jj + git repository (`.jj/` present, git HEAD is detached).

## Commands

All tooling runs through mise (`mise trust && mise install` once). `mise.toml` sets `DEVELOPER_DIR` to
Xcode, because SwiftUI macros need Xcode's toolchain, not the Command Line Tools. Running `swift` directly
outside mise may fail for that reason.

| Command | Purpose |
| --- | --- |
| `mise run test` / `mise run core:test` | Unit tests (`swift test` in `packages/core-swift`) |
| `cd packages/core-swift && swift test --filter StoreTests` | One suite; `--filter 'StoreTests/<name>'` for one test |
| `mise run macos:build` | Release build to `apps/macos/build/Quipu.app` (`scripts/build-app.sh`) |
| `mise run macos:run` / `macos:demo` | Build and open; `demo` uses seeded data in `build/demo-data` |
| `mise run macos:dev` | Debug build in the foreground on `build/demo-data`; `OPENAI_API_KEY` comes from the ignored `mise.local.toml` |
| `mise run macos:self-test [SCENARIO...] [app args]` | End-to-end test in a debug build, all scenarios or the named ones (`recap lists`); screenshots in `build/self-test`, exit code = failure count. It takes the keyboard focus while it runs |
| `mise run clean` | Remove build caches and test output |

Tests use Swift Testing (`@Suite`, `@Test`), not XCTest. There is no linter configured.

App flags: `--data-dir PATH` (keep away from real data in `~/Library/Application Support/Quipu`),
`--seed-demo` (seed only if empty), `--self-test OUTDIR [--only a,b]` (debug builds only).

## Architecture

```
packages/core-swift (TodoCore)   pure logic, no UI, unit tested
apps/macos (Quipu)               SwiftUI + AppKit, depends on TodoCore via local SPM path
```

**Document model.** `TodoState` (Models.swift) is one value-type struct holding every group, list, task,
step and attachment in `[ID: T]` dictionaries. IDs are lowercase UUID strings. `Day` is a calendar date
value (not a `Date`); My Day membership is `task.committedDay == today`, so My Day empties overnight.

**Single mutation path.** `TodoStore` is the `@Observable` source of truth. Every change must go through
`mutate { state in ... }`, which:
1. copies state, applies the closure, and no-ops if nothing changed;
2. calls `Database.apply(from:to:)`, which diffs old vs new and upserts/deletes only changed rows in one
   SQLite transaction; on failure it sets `lastError` and keeps the old state;
3. pushes the previous state onto the undo stack (snapshot undo, limit 100; `coalesce:` key merges
   consecutive edits such as typing a note).

So undo/redo and persistence come for free; never write to the database or `state` any other way.
Store methods also encode container semantics (e.g. `addTask` in Important stars, in Planned dues today,
smart lists file into the inbox).

**Reads.** `Queries` (built from state + settings + today) computes smart lists, sorting, Planned date
buckets, My Day suggestions, grouped search and the recap of a period (`Recap.swift`). Keep derived
views here, not in the UI.

**Persistence.** `Database` is a thin sqlite3 wrapper. Schema changes are appended to the `migrations`
array; `PRAGMA user_version` tracks what has been applied. `AppSettings` (in Queries.swift) is not in
SQLite: the app saves it as `settings.json` in the data directory.

**Testability.** `TodoStore` takes injectable `now` and `calendar`, and `database` is optional (in-memory
store). Tests pin a fixed date and UTC calendar.

**macOS app.** `AppModel` holds view state (selection, selected tasks, search, focus counters) on top of
the store and bumps `currentDay` on day change/wake so date-derived UI refreshes. `SystemServices` holds
notifications, the global ⌃⌥Space quick add and the Dock badge. Keyboard shortcuts are listed in
`apps/macos/README.md`.

**Adding tasks.** `DateParser` turns the add field's text into a `TaskDraft` and records where each
detail came from (`spans`), so the field can tint those words and a chip's ✕ can hand them back
(`ignoring:`). AI drafting is the only feature that leaves the Mac: `DraftingPrompt` (core, tested)
holds the instructions, the JSON Schema, the reading of the answer and `answer(_:)`, which writes
drafts back as the model's own answer so a change can be asked for as a follow-up turn.
`OpenAIDrafter` (app) sends it, only when asked and only with a key (settings, else `OPENAI_API_KEY`),
and lists the models Settings offers. Models that do not reason refuse `reasoning.effort`;
`AppModel.draftTasks` then asks again without it. `RecapPrompt` (core) does the same for a recap's
words, sending every task of the period in full; `AppModel.writeRecap` keeps answers per input. In `DraftCard.swift`, `Drafting` keeps each AI
answer as a version (undo, the source text for the stale warning) and `DraftItem.marked` tints what a
change touched. `store.addTasks` adds any number of drafts as one undo step.

**Look.** Theme files (Ghostty syntax) are parsed in `ThemeFile.swift` (core, tested). In the app,
`ThemeStore` loads `config` and `themes/` from the data directory, polls them every second, and
publishes a `Journal` value. Views read it as `@Environment(\.journal)`. Use its colours and fonts and
the sticker views in `Journal.swift`, not system colours. Draw on a sticker with `journal.ink(on:)`.

**Localization.** `L("English text")` in `L10n.swift`: English is the key, a Swift dictionary holds
Simplified Chinese, chosen from the system language. New UI strings need a `chinese` entry.
`DateParser` handles both English and Chinese phrases ("by Friday 3pm", "周五下午3点").

**Self-test.** `SelfTest.swift` (`#if DEBUG`) drives the real window by posting mouse/key events and
finds controls via `.testID("...")` modifiers. When adding UI the scenario depends on, add a `testID`.
Scenarios are named in `scenarios`; each starts from the seeded data on My Day and creates what it needs.
Clicks need Quipu to keep the focus: a click logged with "not key" means another app came to the front,
not that the app broke; rerun that scenario.

## Choosing tests

The self-test takes the keyboard focus from whatever the user is doing (a full run takes about 2 minutes),
so pick tests by what a change touches instead of running everything:

- Core logic: `mise run core:test` (no UI).
- A UI change: only the scenarios that cover it (`mise run macos:self-test recap`, about 15 s), or just
  a screenshot when only the look changed.
- The full self-test only when a change cuts across many scenarios (the self-test itself, shared
  views, the store), and say why before running it.

## Adding a platform

Put it in `apps/<platform>`, add `<platform>:*` tasks to `mise.toml`, and add them to the repo-wide
`build`, `test` and `clean` tasks. Shared code goes in `packages/`.
