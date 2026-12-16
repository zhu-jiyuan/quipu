# Quipu for macOS

A native SwiftUI and AppKit app, built on [`TodoCore`](../../packages/core-swift).
Requires macOS 14+ and Xcode. Run the tasks below from anywhere in the repository.

| Task | What it does |
| --- | --- |
| `mise run macos:run` | Builds and opens the app |
| `mise run macos:demo` | Builds and opens it with sample data in `build/demo-data` |
| `mise run macos:dev` | Runs a debug build in the terminal with the same sample data |
| `mise run macos:build` | Builds `build/Quipu Dev.app` |
| `mise run macos:self-test [SCENARIO...]` | Runs the end-to-end test, or only the named scenarios; screenshots go to `build/self-test` |
| `mise run macos:clean` | Removes the build cache and test output, keeping the built app |

Data lives in `~/Library/Application Support/Quipu`. A build made here is Quipu Dev, another app to macOS
with a dev sticker on its icon, and keeps its data in `~/Library/Application Support/Quipu Dev`; so does a
debug build.

## Adding tasks

The add field reads dates, times, repeats and `#tags` as you type ("周五下午3点交报告", "pay rent on the 1st
#home"). The words it read are tinted, and each detail shows as a chip; a chip's ✕ keeps its words in
the title instead.

For a longer text, such as a pasted note or something dictated, AI can draft the tasks: with an OpenAI
API key in Settings › General › AI, or signed in to an account whose plan includes AI. Then ⌘↩ (or ✨)
sends the field's text to OpenAI, and a card shows the task it drafted with its day, steps and note
(several tasks only for separate goals). Everything on the card can be
edited where it is: Return in a step starts the next, Return in an empty one ends the steps. To have
AI change the drafts, click a suggestion or type what to change; "Undo this change" goes back. If the
text in the field changes, the card says so and ⌘↩ reads it again. Return adds the drafts as one undo
step; Esc stops a request or closes the card. The text and the drafts leave the Mac only when AI is
asked.

With a key, the text goes straight to OpenAI, and a request that fails says so; it never goes to the
plan instead. The key is kept in `settings.json` in the data directory. With none there,
`OPENAI_API_KEY` from the environment is used: for development put it in `mise.local.toml` (ignored by
git) under `[env]`. The model is `gpt-6-luna` unless another is picked from the list Settings fetches
for the key; models that do not reason are asked without the effort setting. Without a key, on a plan,
the text goes to the sync server, which asks OpenAI with a model it picks, keeps none of the text and
only counts the tokens; Esc tells it to stop. Settings › General › AI says who answers now, and Account
shows the plan with this month's requests and tokens. With neither, there is no ✨.

## Memories (回忆)

⌘⇧P, or the pocket beside the date at the top of the sidebar, opens what has been kept: receipts and
finished lists, by month, the latest first, with the one picked shown beside them. Making a receipt is
one way to keep something; putting a finished list away is the other. The pocket shows a receipt if one
is kept and the sticker of the list put away last. Its number counts what was kept since 回忆 was last
open on this Mac, from here or another Mac, and goes as soon as 回忆 is opened.

- A list goes into 回忆 from its right-click menu, or from its header once every task in it is done.
  It leaves the sidebar, and its tasks leave My Day, the smart lists, the suggestions, the badge and
  the reminders. Search still finds them, under 回忆里, and recaps still count them. In 回忆 a list
  can only be read; Back to the sidebar returns it where it was, to its group if that is still there.
  The inbox stays. Putting away and taking back can both be undone.
- Make a receipt (below) and Keep in Memories keeps it as it was printed, words and all; it does not
  change when its tasks do. Looking keeps nothing.

## Making a receipt

Make a receipt, in 回忆, looks back over a period: today, this week, this month, this year or any two
days. A little printer feeds out a receipt in the current theme: a title
for the period, a note from the cashier, the total against the period before, picks, totals by list,
a chart, the streak, the earliest and latest finish. The stamp comes down and stickers fly; with
Reduce Motion on, it is all there at once.

With AI, by a key or a plan, the title, the note, the picks, the keywords and a caption to post are written
from every task done in the period, steps and notes included, in four tones with three takes each,
in one request per period (a year of about 1,300 tasks is roughly 80,000 tokens and ten seconds).
The words never say how they were written. Without AI, or if the request fails, plain words from the
figures take their place.

Save picture puts a 1080 × 1440 picture in Downloads; Copy picture and Share… hand it on. Print
receipt… prints the whole receipt with the full list, on as many pages as it takes. Steps keep no
time of their own, so they count with their task.

## Lists and groups

Every list has a sticker, a shape in one of the five sticker colours; a group is a folder sticker in a
colour with an icon on it. Tasks, the inbox that takes what is added without a list, is built in like
the smart lists and sits with them, a sage sticker with a tray on it: it cannot be changed, only hidden.
Its tasks are ticked with that sticker. The lists outside groups and the
groups share one order, which is yours: drag either anywhere. One rule per gesture:

- Click a list to open it; click anywhere on a group's row to fold or unfold it.
- The bar at the foot of the sidebar, on the line of the add field, makes a list (⌘L): an untitled one
  at the very bottom, under everything, opened, with the same card as Edit… by it. Type its name and
  pick its colour and shape there, all shown at once; Done or Return keeps it and leaves you in its add
  field, Revert or Escape takes it away again, a click elsewhere keeps it as it is. Under the pointer
  a group's header shows a small next sticker for a list in that group, and an empty group holds only
  its next sticker; both make the list in the group the same way. Shapes and colours come in turn.
- A list dropped onto the middle of another makes a group of the two in that list's place, named on
  the group's card that opens with it. Onto a list in a group it joins that group. ⇧⌘L or a right
  click below the rows makes an untitled group at the very bottom with its card, as New list does; a
  list's Move list to › New group… makes one where the list was (after its group, if it was in one).
  Ungroup lists leaves the lists where the group was.
- Edit… opens a card by the row for the name, colour and shape (a group: icon). Picks show at once;
  Revert, or Escape, puts it back.
- A right click on a row opens its menu; on a smart list or Tasks it only hides the row. A right click
  below the rows makes a list or a group, or brings back hidden lists, as Settings › Lists does.
- Dragging a list, or a group by its row, shows what a drop would do: near a row's top or bottom edge
  it goes before or after that row, a list in or out of a group, a group only among the rows outside
  groups; near the top edge of a group's row it goes before the group. Onto the rest of a group's row
  a list goes in, lighting up the whole group, and a folded one opens if the drag stays. Onto the bar
  at the foot either goes to the very bottom, a list leaving its group. Tasks go onto a list to move
  there, or onto My Day, Important, Planned or Completed to do what that list means; anywhere else
  they are refused.
- A frame dragged from blank space (the margins beside the rows, the gaps, the space below them) picks
  the lists it touches, or the groups when it touches no list; with ⌘ it adds to them. Dragging a row
  still moves it. ⌘-click picks several lists, or several groups (never both), with a light blue wash;
  ⇧-click picks every one from the last clicked; a click on a row or on blank space, or Escape, lets
  them go. A picked row's right click acts on all of them: lists can change their look together (the
  card without a name; a pick changes every one, Revert puts each back), move into a group or make a
  new one, leave their groups, be put away or be deleted; groups can be ungrouped. Dragging a picked
  row takes the others along, in their order, under the same drop rules. Each is one undo step.

A group is a little stack of paper in its colour with its lists on the top sheet; folded, its lists'
stickers lie fanned out and the number is what is left to do in them. The current list wears a strip of
tape in its own colour, and the row under the pointer is shaded in pencil. Today's date heads the
sidebar.

A task is ticked with its list's sticker: an open task shows the sticker's dashed outline, a done one
the sticker itself with a check on it. A step keeps a circle.

## A narrow window

The window narrows to one task list, 360 wide, and nothing in it is ever cut. Dragging it narrower folds
the sidebar first, then closes the detail or the suggestions; widening brings the sidebar back once it
fits. A task opened where there is no room slides its detail in beside the list, never over it: the
sidebar makes way, and below 690 the window widens just enough, giving the width back when the detail
closes. A folded or hidden sidebar leaves a sticker beside the traffic lights: it, ⌃⌘S or ⌘F slides the
sidebar out as a drawer, and so does holding a dragged task on it. ⌘2 shrinks the window to one list.

## Themes

The look comes from plain files in the data directory, in [Ghostty](https://ghostty.org)'s syntax.
Saving one restyles the window within a second.

```
config            theme = Journal            (or theme = light:Journal,dark:Night)
                  font-family = JetBrainsMono Nerd Font
                  font-family = PingFang SC  (later families fill in what earlier ones lack)
                  title-font-family = ...
                  font-size = 13
themes/<Name>     one theme per file; the file name is the theme name
```

A Ghostty theme file works as it is:
- `background` is the paper and `foreground` the ink.
- `cursor-color` is the accent.
- `selection-background` is the white of labels and cards.
- `palette` slots 1 to 5 are the sticker colours: coral, sage, butter, blue, pink.

This app adds its own keys:
- `paper = grid|dot|ruled|plain` and `paper-size`
- `paper-line-color`, and `paper-margin-color`: the margin line, drawn where the sidebar ends (without
  it, a dashed line)
- `stickers = true|false` and `sticker-border`
- `sidebar = rows|grid`: a row for each list, or stickers in a grid like an album page, smart lists as
  stamps and groups as pockets. The stamps stand evenly apart in one row, their names a size smaller
  if need be; in a sidebar too narrow for that, they take the grid's columns

A theme changes only the look; what each click and drag does is the same in all of them. A Ghostty
theme has none of these keys, so it gets plain paper, flat stickers and rows. The built-in
themes are Journal, Sticker Grid (贴纸格: Journal laid out as a grid) and Notebook Paper; a file with
the same name replaces one. Settings › Appearance picks a
theme, duplicates the current one into the folder, and lists any line that was skipped and why.

The end-to-end test is compiled into debug builds only. It posts mouse and key events to the app's own
window, so it needs no system permissions; its windows are clear and it never takes the focus, so a run
shows nothing on screen.

## Account and sync

Quipu needs no account. A build that knows a sync server has Account in Settings › General. Sign In
with GitHub… opens GitHub in the browser; once you allow it there, Quipu is signed in. Accounts are by
invitation, and one that was not invited is told so. From GitHub the server learns your account's id
and name and nothing else.

Signed in, your groups, lists, tasks, steps and kept receipts are stored on the server and kept the
same on every Mac you sign in on: within a couple of seconds of a change here, and within half a minute
of one made elsewhere. What a Mac already holds when you sign in is added to the account. Attachments
and settings stay on the Mac. Changes made on two Macs meet a field at a time; for the same field, the
one that reaches the server last stands. A change from another Mac empties undo. Sign Out keeps
everything on the Mac and stops syncing. The session is kept in `account.json` in the data directory.

An account can have a plan that includes AI. Then AI works without a key of your own (see Adding
tasks), and Account shows the plan and this month's AI requests and tokens, as of the last sync.

`QUIPU_SYNC_SERVER=https://… mise run macos:build` makes a build for a server, and a release build
takes it from the repository variable of that name. A debug build reads it from the environment: put
it in `mise.local.toml`. The server has a repository of its own, `quipu-server`.

## Releases and updates

Pushing a tag such as `v1.2.0` runs `.github/workflows/release.yml` on a GitHub-hosted Mac: it runs
the core's tests, builds the app with version 1.2.0 and the repository's name in its Info.plist, and
publishes a GitHub Release with `Quipu-1.2.0.dmg` to install from and `Quipu-1.2.0.zip`, which the
app's own updates use. The release's notes, also shown on the update card, are the tag's message
(`git tag -a v1.2.0 --cleanup=whitespace -F notes.md`); a tag without one gets the subjects of the
commits since the tag before. A tag is `v` and up to three numbers. The build is for Apple silicon only
(macOS 14 or later), signed ad hoc and not notarized.

Because Apple has not checked it, macOS refuses a copy that a browser downloaded the first time it is
opened, whether it came as the disk image or the zip. Open the disk image, drag Quipu to Applications
and open it; when macOS says it was not opened, choose Done, then go to System Settings › Privacy &
Security, find the note that Quipu was blocked, choose Open Anyway and confirm. This is needed once:
updates the app installs itself are not marked as downloaded.

A copy fetched in Terminal is not marked as downloaded either, so this installs the latest release
with nothing to confirm:

```sh
curl -fsSL https://raw.githubusercontent.com/zhu-jiyuan/quipu/main/apps/macos/scripts/install.sh | sh
```

`scripts/install.sh` checks for Apple silicon and macOS 14, takes the zip of the latest release, puts
Quipu in Applications in place of a copy already there (stopping it if it is running), links the
`quipu` command inside it (`Contents/Helpers/quipu`, see [`apps/cli`](../cli)) into `~/.local/bin`,
refreshes the Claude Code skill if it is installed, and opens Quipu.

A released build looks for a newer release on GitHub when Quipu › Check for Updates… is chosen, and on
its own once a day, which Settings › General › Updates can turn off. It asks GitHub's API for the
latest release of the repository it was built from and sends nothing else about you or your tasks; the
repository has to be public for this to work. When there is a newer version, a card shows both
versions and the release notes. Update and Relaunch downloads the zip, checks it against the SHA-256
that GitHub reports, unpacks it, checks that it is Quipu, the version the release names and newer than
this one, with an intact signature, puts it in place of the running app and opens it again with the
same arguments. If any step fails, the app is left as it was. A copy that cannot replace itself (opened
from a disk image or from Downloads, where macOS runs it from a hidden read-only place, or in a folder
it cannot write) offers the release page instead. If macOS asks whether Quipu may update apps, allow it
under App Management in Privacy & Security, or use the release page.

Local builds have no updates: no menu item, no setting, no check. To try them,
`QUIPU_VERSION=0.0.1 QUIPU_REPOSITORY=owner/name mise run macos:build` makes a build that updates from
that repository. With a version it is Quipu, not Quipu Dev, and opens the data of the Quipu in use unless
it is given another: `open -n build/Quipu.app --args --data-dir "$PWD/build/demo-data"`.

## Layout

```
Sources/Quipu
  App, ContentView      Where the app is put together; the window's three panes
  PaneLayout            Which panes the window's width holds: what folds, what closes, when it widens
  AppCommands           The menu bar
  AppModel              Selection and focus on top of the store
  TaskField             The add field, which tints the words the date parser read
  Drafter               What is asked of AI (drafts, a change to them, a recap's words) and of whom
  OpenAI                Asking OpenAI directly with the person's key; the models Settings offers
  DraftCard             The drafts to edit, or to have AI change, before adding
  *View, TaskRow        Sidebar | task pane | detail or suggestions
  Sidebar*, SmartList   The sidebar: rows and what both layouts share, the grid layout, cards, drops
  MemoriesView          回忆: kept receipts and lists put away
  RecapView, Receipt    Making a receipt: its printer and motion, the receipt, the picture, printing
  Reminders, QuickAdd   Notifications; the ⌃⌥Space panel
  AttachmentFiles       The copies of attached files in the data directory
  Updater, UpdateSheet  Asking GitHub for a newer release and putting it in place; its card
  Cloud, GitHubSignIn   The account, when to sync and the server's AI; signing in through the browser
  CloudSettings         The account in Settings
  DateText, DatePopover How a day, a time and a repeat read; the pop-up that picks a date
  Stage                 How windows come forward; the self-test swaps it to stay unseen
  ThemeStore, Journal   Theme and config files, hot reload; paper and sticker views
  SelfTest*, TestID     Debug-only end-to-end test: runner, driver, scenarios; control names
Resources/Info.plist    App bundle metadata; a release build adds its version, repository and sync server
scripts/                Bundle building, icon drawing, self-test runner, the installer
```

## Keyboard

| Keys | Action | Keys | Action |
| --- | --- | --- | --- |
| ⌘N | New task | ⌘D | Toggle completed |
| ⌘L | New list | ⌘⇧I | Toggle important |
| ⌘⇧L | New group | ⌘T | Add to or remove from My Day |
| ⌘⇧N | New list from task | ⌘⌫ | Delete |
| ⌘F | Search | ⌘Z / ⌘⇧Z | Undo / redo |
| ⌘⇧E | Rename list | ⌘⇧D | Hide or show completed |
| ⌘1 / ⌘2 | Normal / minified view | ⌘⌥0 | Toggle suggestions |
| ⌃⌥Space | Quick add, system-wide | ⌘P | Print list |
| ⌘↩ | Draft tasks from the add field's text with AI | ⌘⇧P | 回忆: kept receipts and finished lists |

Several tasks are picked with ⌘-click and ⇧-click, or with a frame dragged from the blank space under
them (with ⌘ it adds to them); the keys above, the right-click menu and a drag onto a list act on all
of them. A drag that starts on a task moves it.
