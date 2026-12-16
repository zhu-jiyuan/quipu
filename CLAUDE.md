# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

A local to-do app that recreates Microsoft To Do's behaviour (My Day + suggestions, smart lists,
steps, reminders, repeats, natural-language dates). Written from scratch: never copy Microsoft code,
images, sounds or string tables. `docs/FINDINGS.md` records what behaviour was inferred from the original
and which rules are judgement calls; check it before changing core behaviour, and update it when a
behaviour decision changes.

It needs no account. Signed in with GitHub, by invitation, a person's lists and tasks are also kept on
a sync server and on their other Macs. The server is not in this repository: it is `quipu-server`, Go
and PostgreSQL, and its README has the protocol.

The repo is a colocated jj + git repository (`.jj/` present, git HEAD is detached).

## Commands

All tooling runs through mise (`mise trust` once). `mise.toml` sets `DEVELOPER_DIR` to Xcode, because
SwiftUI macros need Xcode's toolchain, not the Command Line Tools. Running `swift` directly outside mise
may fail for that reason.

| Command | Purpose |
| --- | --- |
| `mise run test` | Every unit test suite: `core:test` and `cli:test` |
| `mise run core:test` / `mise run cli:test` | The core's tests (`packages/core-swift`) / the command line's (`apps/cli`) |
| `cd packages/core-swift && swift test --filter StoreTests` | One suite; `--filter 'StoreTests/<name>'` for one test |
| `mise run macos:build` | Release-configuration build to `apps/macos/build/Quipu Dev.app` (`scripts/build-app.sh`); with `QUIPU_VERSION` set, `Quipu.app`, the release; with `QUIPU_REPOSITORY` (`owner/name`) as well, one that updates itself from that repository's releases; with `QUIPU_SYNC_SERVER` (a URL), one that can sign in to that sync server |
| `mise run macos:run` / `macos:demo` | Build and open; `demo` uses seeded data in `build/demo-data` |
| `mise run macos:dev` | Debug build in the foreground on `build/demo-data`; `OPENAI_API_KEY` and `QUIPU_SYNC_SERVER` come from the ignored `mise.local.toml` |
| `mise run macos:self-test [SCENARIO...] [app args]` | End-to-end test in a debug build, all scenarios or the named ones (`recap list-drag`); screenshots in `build/self-test`, exit code = failure count. Its windows are not seen and it takes no focus |
| `swift run --package-path apps/cli quipu --data-dir apps/macos/build/demo-data tasks` | Try the command line on the demo data |
| `mise run clean` | Remove build caches and test output |
| Push a tag such as `v1.2.0`, made with `git tag -a v1.2.0 --cleanup=whitespace -F notes.md` | `.github/workflows/release.yml` tests the core, builds with the tag's version and the repository, and publishes a GitHub Release with `Quipu-1.2.0.dmg` (to install from) and `Quipu-1.2.0.zip` (what the updater takes). Its notes, which Quipu's update card shows too, are the tag's message, written for the people using Quipu; a tag without one gets the subjects of the commits since the tag before. No file in the repository keeps them |

Tests use Swift Testing (`@Suite`, `@Test`), not XCTest. There is no linter configured.

App flags: `--data-dir PATH` (without it, the folder named after the app in
`~/Library/Application Support`: `Quipu` for the release, `Quipu Dev` for any other build), `--seed-demo`
(seed only if empty), `--self-test OUTDIR [--only a,b]` (debug builds only).

## Architecture

```
packages/core-swift (TodoCore)   pure logic, no UI, unit tested
apps/macos (Quipu)               SwiftUI + AppKit, depends on TodoCore via local SPM path
apps/cli (quipu)                 the command line and its Claude Code skill, on TodoCore; inside Quipu.app
```

**Document model.** `TodoState` (Models.swift) is one value-type struct holding every group, list, task,
step and attachment in `[ID: T]` dictionaries. IDs are lowercase UUID strings. `Day` is a calendar date
value (not a `Date`); a task is in My Day when `task.committedDay == today`, or when it is due today and
was not removed today (`Queries.isInMyDay`), so My Day empties overnight. The lists outside groups and
the groups share one order by `position` (`TodoState.sidebarItems`); a list in a group is ordered
within it.

**Single mutation path.** `TodoStore` is the `@Observable` source of truth. Every change must go through
`mutate { state in ... }`, which:
1. copies state, applies the closure, and no-ops if nothing changed;
2. calls `Database.write`, which takes SQLite's write lock and plans the change inside it: if another
   program on the Mac (the `quipu` command) committed since this store last read, the store first adopts
   what is there now, emptying undo as for a change from another Mac, and the closure runs on that. It
   then diffs old vs new and upserts/deletes only changed rows in that one transaction, along with what
   the change owes the server if the store is linked to an account (Sync, below); on failure it sets
   `lastError` and keeps the old state;
3. pushes the previous state onto the undo stack (snapshot undo, limit 100; `coalesce:` key merges
   consecutive edits such as typing a note).

So undo/redo and persistence come for free; never write to the database or `state` any other way.
SQLite's `data_version` tells a connection that another one committed; the app also looks every second
(`refreshIfChangedElsewhere`, from `AppModel`), so another program's change shows without a restart.
Store methods also encode container semantics (e.g. `addTask` in Important stars, in Planned dues today,
smart lists file into the inbox) and what a drop means (`put(_:into:)`, `moveLists`, `moveGroups`,
`stackLists`), so the app only says what was dropped where. An action on lists or groups takes any
number of them and is one undo step; one item is a batch of one.

**Reads.** `Queries` (built from state + settings + today) computes smart lists, sorting, Planned date
buckets, My Day suggestions, grouped search and the recap of a period (`Recap.swift`). Keep derived
views here, not in the UI.

**Memories (回忆).** A list put away has `archivedAt` set. `TodoState.lists(inGroup:)` leaves it out
of the sidebar and `Queries.isActive` out of every smart list, suggestion, badge and reminder; search
puts its hits in `.hitMemories`. A kept receipt is a `KeptRecap` whose `content` is the app's
`RecapContent` as JSON, so it stays as printed. `MemoriesSheet` (MemoriesView.swift) shows both and
owns the sheet's frame and toast; `RecapMaker` (RecapView.swift), shown inside it, makes a receipt.
The sidebar opens it from `MemoryPocket`, whose number is `Queries.unseenMemories`: what was kept after
`settings.memoriesSeenAt`, which `store.markMemoriesSeen()` sets as the sheet opens and closes, and
which a store sets when it first opens, so what was there before is not new.

**Persistence.** `Database` is a thin sqlite3 wrapper. Schema changes are appended to the `migrations`
array; `PRAGMA user_version` tracks what has been applied. `AppSettings` (AppSettings.swift) is not in
SQLite: the store reads it from the `settingsFile` it is given (`settings.json` in the data directory)
and writes it back whenever `store.settings` changes. A key the file lacks keeps its default.

**Testability.** `TodoStore` takes injectable `now` and `calendar`, and `database` is optional (in-memory
store). Tests pin a fixed date and UTC calendar.

**macOS app.** `AppModel` holds view state (selection, selected tasks, search, focus counters) on top of
the store and bumps `currentDay` on day change/wake so date-derived UI refreshes. What is not view state
has a type of its own that the model only holds: `Drafter` (what is asked of AI, and of whom),
`AttachmentFiles` (the copies of attached files), `Updater` (updates), `Cloud` (the account, when to
sync and the server's AI). `QuipuApp` (App.swift) puts the app together; its `Services` hold the
reminders (Reminders.swift), the global ⌃⌥Space quick add (QuickAdd.swift) and the Dock badge, and
`ContentView` calls `services.sync()` when the document, the badge setting or the day changes. The menu
bar's commands are in AppCommands.swift. Whatever brings a window forward goes through the `Stage`
chosen in `QuipuApp` (Stage.swift), never `NSApp.activate` directly. Keyboard shortcuts are listed in
`apps/macos/README.md`.

**Adding tasks.** `DateParser` turns the add field's text into a `TaskDraft` and records where each
detail came from (`spans`), so the field can tint those words and a chip's ✕ can hand them back
(`ignoring:`). AI drafting and, for someone signed in, sync are what send the person's text off the Mac (the
update check, below, sends nothing of theirs): `DraftingPrompt` (core, tested)
holds the instructions, the JSON Schema, the reading of the answer and `answer(_:)`, which writes
drafts back as the model's own answer so a change can be asked for as a follow-up turn.
`Drafter` (app, `model.drafter`) sends it, only when asked, and picks whom to ask: with a key (settings,
else `OPENAI_API_KEY`) OpenAI directly, through `OpenAI` (OpenAI.swift), which also lists the models
Settings offers; without one, signed in to an account with a plan, the sync server, through
`cloud.ask`; otherwise nobody, and there is no AI button. A request with a key that fails is shown and
never goes to the server instead. Models that do not reason refuse `reasoning.effort`; `OpenAI` then
asks again without it. `RecapPrompt` (core) does the same for a recap's words, sending every task of
the period in full; `drafter.writeRecap` keeps answers per input, whoever gave them.
In `DraftCard.swift`, `Drafting` keeps each AI answer as a version (undo, the source text for the stale
warning) and `DraftItem.marked` tints what a change touched. `store.addTasks` adds any number of drafts
as one undo step.

**Release and Dev.** Only a build with `QUIPU_VERSION`, which the release workflow sets, is Quipu.
`build-app.sh` makes any other build Quipu Dev, with the id `me.quipu.app.dev` and a dev sticker on its
icon (`make-icon.swift dev`), so macOS keeps the two apart. A program keeps its data in the folder named
after its app (`TodoStore.standardDirectory(for:)`; the command finds its app with
`Quipu.app(containing:)`), and one outside an app, such as a debug build or `swift run quipu`, is Quipu
Dev too. So nothing built here opens the data of the Quipu in use, except a build made with a version to
try updates: open that one with `--data-dir`. A Dev build signs in to a sync server run for it, never to
the one people use.

**Updates.** Only a build whose Info.plist names a repository (`QuipuRepository`, written by
`build-app.sh` from `QUIPU_REPOSITORY`) has an `Updater` (Updater.swift, `model.updater`); without one
there is no menu item, setting or check. `Release` (core, tested) reads GitHub's latest-release answer,
compares versions, picks the zip and decides whether an unpacked bundle is the update. The updater asks
from Check for Updates… and, when `checkForUpdates` is on, once a calendar day (`lastUpdateCheck`) at
launch and on day change; it sends no identifiers. Installing downloads the zip, checks its SHA-256
against the asset's `digest`, unpacks it with `ditto`, checks bundle id, version and `codesign
--verify`, swaps it in with `replaceItemAt` and relaunches through `open -n`; the new copy waits for the
old process (`QUIPU_REPLACED_PROCESS`), which holds the quick-add hot key until it quits. A copy it
cannot replace (not an `.app`, translocated, not writable) offers the release page instead.
`UpdateSheet` shows its `notice`. Its transport and relaunch are injected in `QuipuApp`; the self-test
gives it a `FakeGitHub` and a throwaway bundle in the data directory (SelfTest.swift).

**Sync.** Off until someone signs in: a store that is not linked records nothing and sends nothing.
`TodoState.syncTables` (SyncRows.swift) names what is synced (groups, lists, tasks, steps, kept
receipts; attachments and settings are not) and turns each row into a `SyncRow`, its `Codable` JSON
without the id. A linked store (`store.link(inbox:)`, which also gives the inbox the account's id)
keeps a `SyncLedger`: every `mutate`, undo and redo records, in the same SQLite transaction, which rows
the server is owed whole and which only by field (`SyncMark`); `ledger.request` turns that into put,
patch and delete. The server applies them in the order they arrive, a field at a time, so changes to
different fields of one row both stand and a deletion wins over an edit, and answers with every row
changed since the cursor. `ledger.merge` takes the answer in: what is still owed here wins over it, a
row that lost what it belonged to is mended (`dropDanglingReferences`: a task of a list deleted
elsewhere goes to the inbox), and a change from elsewhere empties the undo stack, whose snapshots
would undo it too. The first answer after linking is the whole truth: what the server has wins, and
what it has never seen is offered. `SyncEngine` sends rounds until nothing is owed. To keep this
working: the state changes only through `mutate` and `merge`; a field added to a synced model needs a
default when decoded, since rows written before it lack it; an id made from another row's
(`derivedID`, as for a repeating task's next one) is the same on every device. In the app, `Cloud`
(Cloud.swift, `model.cloud`) keeps the account in `account.json` in the data directory, signs in
through the browser (`GitHubSignIn`: PKCE and a listener on a loopback port; the server changes the
code for a session) and syncs within two seconds of a change, when the app comes forward and every
30 s. Each answer also says what the account has (`SyncAnswer.account`: its plan and this month's AI
usage; none from a server older than that), which `SyncEngine.account` and then `Cloud` keep in memory
only. On a plan, `cloud.ask` puts the drafter's question to the server, which asks OpenAI itself: POST
`/ai`, then GET `/ai/{id}` while it answers 202, all within the time the drafter allows; a question
given up on (cancelled, out of time, failed) gets a DELETE, an answer brings the next sync forward so
the usage shown is fresh, a 401 ends the session as from `/sync` and a 403 drops the plan. Only a
build that knows a server has one: `QuipuSyncServer` in Info.plist, written by `build-app.sh` from
`QUIPU_SYNC_SERVER`, or that variable in the environment of a debug build. Its transport and browser
are injected in `QuipuApp`; the self-test gives it a `FakeCloud` (SelfTest.swift).

**Command line.** `apps/cli` is `quipu`, for changing many tasks at once and for Claude Code. It
opens the data folder as the app does (`TodoStore(directory:)`) and, when `account.json` is there, links
the store, so what it changes is recorded for sync and the app sends it; it never talks to the server
itself. Every change is a store method, so a command means what the matching action in the app means.
`Quipu` (Quipu.swift) runs one invocation, `Session` the commands, `Arguments` the options (each command
says which it takes), `Printer` the text and `--json` output; `Skill` is the SKILL.md that `quipu skill
install` writes to `~/.claude/skills/quipu`. A new command or option goes in `Quipu.usage` and
`Skill.text` too. `build-app.sh` puts the binary in the app's `Contents/Helpers/quipu`; the installer
links it in `~/.local/bin` and refreshes an installed skill.

**Look.** Theme files (Ghostty syntax) are parsed in `ThemeFile.swift` (core, tested). In the app,
`ThemeStore` loads `config` and `themes/` from the data directory, polls them every second, and
publishes a `Journal` value. Views read it as `@Environment(\.journal)`. Use its colours and fonts and
the sticker views in `Journal.swift`, not system colours. Draw on a sticker with `journal.ink(on:)`.
A theme only changes the look: `sidebar = grid` (the Sticker Grid built-in) swaps the sidebar's rows for
tiles, with the same actions and drops. In every theme a task is ticked with its list's sticker
(`CompletionSticker`, an open one its dashed `StickerOutline`), and a list is made from the next list's
sticker with a plus on it (`NewListSticker`). Tasks, the inbox, looks like a built-in, not by what it
stores: every reader takes a list's sticker from `TaskList.displaySticker` (the inbox's is
`TaskList.inboxSticker`, a sage circle), and where it is drawn as an icon it is `InboxSticker`, with a
tray. The line where the sidebar ends is the paper's margin line (`paper-margin-color`).

**Localization.** `L("English text")` in `L10n.swift`: English is the key, a Swift dictionary holds
Simplified Chinese, chosen from the system language. New UI strings need a `chinese` entry.
`DateParser` handles both English and Chinese phrases ("by Friday 3pm", "周五下午3点").

**Sidebar.** Plain views in a ScrollView, not a List: on macOS a List is a table that keeps clicks,
drops onto rows, text editing in rows and their menus for itself. SidebarView.swift holds the rows
layout and what both layouts share, SidebarGrid.swift the grid layout, SidebarCards.swift the cards
for a name and look, SmartList.swift the smart lists' names, icons and colours. A place to go to is a
`SidebarSpot` (its title, count, whether it is current or a drop target, what a drop on it does), built
once in `SidebarView` and only drawn by a row or a tile. Drops go through `SidebarDropDelegate`
(SidebarDrops.swift). What is dragged is a `Dragged` (tasks, lists or groups, with its text form),
noted by `model.beginDrag` as a drag starts (a list row's or a group header's `onDrag`, a task row's
`itemProvider`), since a row has to answer before the dragged text can be read; `model.drop(_:on:)`
hands it to the store. A row answers by `RowZone`: its edges (a tile's left and right) insert before
or after it, its middle stacks a list onto it to make a group; a group header's top edge puts what is
dragged before the group, the rest takes a list in. Both layouts draw `TodoState.sidebarItems` in
order, the grid as runs of tiles with a group's pocket between them. The inbox is drawn with the smart
lists and, like them, takes only tasks; a next sticker takes a list, and the bar at the foot a group
too. A ⌘- or ⇧-click picks several lists, or several groups, never both (`model.picked`); so does a
frame dragged from blank space (`Marquee`, SidebarMarquee.swift: rows report where they are with
`pickFrame`, and the gesture sits behind them, so a drag that starts on a row still moves it). A picked
row's drag, menu and look card act on every picked one (`model.lists(for:)`, `model.groups(for:)`).
In the task list, still a List, a drag modifier placed after
`listRowBackground` hides the background. A frame dragged from the blank space
under its rows picks tasks: `TableMarquee` watches the List's own table, which has no rubber band.

**Self-test.** `#if DEBUG`, in three parts: `SelfTest` picks the scenarios, runs each from the seeded
data on My Day and counts the checks; `Driver` (SelfTestDriver.swift) works the windows with real mouse
and key events and finds controls by their `.testID("...")` (TestID.swift); the scenarios are in
SelfTestScenarios.swift, one feature each. A new scenario is a method there and a line in
`SelfTest.scenarios`; UI it depends on needs a `testID`. The run uses `Stage.behind`: no Dock icon, no
focus taken, and every window clear and letting the pointer through, since a window of an app that is
not active still comes up right behind the frontmost one, over the others. The driver makes the app's
windows act as key, since a window that is not key ignores clicks, selection and typing. Drags and
context menus are asked of the views directly, so nothing moves the pointer or pops up. A `Menu` button
is never clicked in a scenario: its menu would show on screen, and its tracking cannot be ended from
inside while the app is not active.

## Code

- The code is the comment. A comment is written only for an implementation that is not the normal one
  (a workaround for the system, a framework, SQLite or a model), to say why. No doc comments that
  describe, no `// MARK:`, no section labels.
- Concise, high cohesion, low coupling. A rule lives once, in the type it belongs to (what a drop
  means is the store's, how a date reads is `DateText`'s); a view asks for it and draws. A type takes
  what it uses (`RecapContent` a store and a day, `Drafting` a drafter), not the whole `AppModel`.
  Nothing is kept for a caller that does not exist: no unused parameter, default, test ID or wrapper
  with one caller.
- SOLID. In particular, code that runs in production never checks for a test or any other mode: the
  difference is injected where the app is put together (as `Stage` is), and a type or file has one job.

## Choosing tests

A run tests what the current change touches, and nothing else:

- Core logic: `mise run core:test`.
- The command line: `mise run cli:test`.
- A UI change: the scenarios for the behaviour that changed (`mise run macos:self-test list-drag`), not
  the ones for whatever sits near it in the same file or view. If a scenario also checks other things,
  split it.
- A change that reaches across the app (the driver, shared views, the store): the full run.
- What goes over the wire (the core's `Sync*`): also `SyncEndToEndTests`, which only runs against the
  real server, from a checkout of `quipu-server`: `QUIPU_CORE=<this repo>/packages/core-swift mise run e2e`.

## Adding a platform

Put it in `apps/<platform>`, add `<platform>:*` tasks to `mise.toml`, and add them to the repo-wide
`build`, `test` and `clean` tasks. Shared code goes in `packages/`.
