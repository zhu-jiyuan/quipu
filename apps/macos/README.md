# Quipu for macOS

A native SwiftUI and AppKit app, built on [`TodoCore`](../../packages/core-swift).
Requires macOS 14+ and Xcode. Run the tasks below from anywhere in the repository.

| Task | What it does |
| --- | --- |
| `mise run macos:run` | Builds and opens the app |
| `mise run macos:demo` | Builds and opens it with sample data in `build/demo-data` |
| `mise run macos:dev` | Runs a debug build in the terminal with the same sample data |
| `mise run macos:build` | Builds `build/Quipu.app` |
| `mise run macos:self-test [SCENARIO...]` | Runs the end-to-end test, or only the named scenarios; screenshots go to `build/self-test` |
| `mise run macos:clean` | Removes the build cache and test output, keeping the built app |

Data lives in `~/Library/Application Support/Quipu`.

## Adding tasks

The add field reads dates, times, repeats and `#tags` as you type ("周五下午3点交报告", "pay rent on the 1st
#home"). The words it read are tinted, and each detail shows as a chip; a chip's ✕ keeps its words in
the title instead.

For a longer text, such as a pasted note or something dictated, put an OpenAI API key in Settings ›
General › AI. Then ⌘↩ (or ✨) sends the field's text to OpenAI, and a card shows the task it drafted
with its day, steps and note (several tasks only for separate goals). Everything on the card can be
edited where it is: Return in a step starts the next, Return in an empty one ends the steps. To have
AI change the drafts, click a suggestion or type what to change; "Undo this change" goes back. If the
text in the field changes, the card says so and ⌘↩ reads it again. Return adds the drafts as one undo
step; Esc stops a request or closes the card. The text and the drafts leave the Mac only when AI is
asked. The key is kept in `settings.json` in the data
directory. With none there, `OPENAI_API_KEY` from the environment is used: for development put it in
`mise.local.toml` (ignored by git) under `[env]`. The model is `gpt-6-luna` unless another is picked
from the list Settings fetches for the key; models that do not reason are asked without the effort
setting.

## Memories (回忆)

⌘⇧P, or 回忆 beside the date at the top of the sidebar, opens what has been kept: receipts and
finished lists, by month, the latest first, with the one picked shown beside them. Making a receipt is
one way to keep something; putting a finished list away is the other.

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

With an OpenAI key, the title, the note, the picks, the keywords and a caption to post are written
from every task done in the period, steps and notes included, in four tones with three takes each,
in one request per period (a year of about 1,300 tasks is roughly 80,000 tokens and ten seconds).
The words never say how they were written. Without a key, or if the request fails, plain words from
the figures take their place.

Save picture puts a 1080 × 1440 picture in Downloads; Copy picture and Share… hand it on. Print
receipt… prints the whole receipt with the full list, on as many pages as it takes. Steps keep no
time of their own, so they count with their task.

## Lists and groups

Every list has a sticker, a shape in one of the five sticker colours; a group is a folder sticker in a
colour with an icon on it. Tasks, the inbox that takes what is added without a list, sits with the smart
lists, apart from the lists made: its sticker can be changed, but it cannot be renamed, moved, grouped
or put away. One rule per gesture:

- Click a list to open it; click anywhere on a group's row to fold or unfold it.
- The next sticker after the lists, the one a new list will get with a plus on it, makes a list
  (⌘L). Under the pointer a group's header shows a small one for a list in that group, and an empty
  group holds only its next sticker. The new list is named in a row where it will live; a click
  on its sticker picks another. Return makes it and opens it ready for its first task; Escape drops it;
  clicking elsewhere makes it too. Shapes and colours come in turn.
- A list dropped onto the middle of another makes a group of the two, named on the group's card that
  opens with it. Onto a list in a group it joins that group. ⇧⌘L, a right click below the rows, or a
  list's Move list to › New group… make a group too. A new group goes first among the groups.
- Edit… opens a card by the row for the name, colour and shape (a group: icon). Picks show at once;
  Revert, or Escape, puts it back.
- Under the pointer, ⋯ takes the place of the count and opens the same menu as a right click. A right
  click below the rows makes a list or a group, or brings back hidden smart lists.
- Dragging a list shows what a drop would do: near a row's top or bottom edge it goes before or after
  that row, in or out of a group; onto a group's row it goes in, lighting up the whole group, and a
  folded one opens if the drag stays; onto the next sticker after the lists it goes last, out of its
  group. Tasks go onto a list to move there, or onto My Day, Important, Planned or Completed to do what
  that list means; anywhere else they are refused.

A group is a little stack of paper in its colour with its lists on the top sheet; folded, its lists'
stickers lie fanned out and the number is what is left to do in them. The current list wears a strip of
tape in its own colour, and the row under the pointer is shaded in pencil. Today's date heads the
sidebar.

A task is ticked with its list's sticker: an open task shows the sticker's dashed outline, a done one
the sticker itself with a check on it. A step keeps a circle.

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
  stamps and groups as pockets

A theme changes only the look; what each click and drag does is the same in all of them. A Ghostty
theme has none of these keys, so it gets plain paper, flat stickers and rows. The built-in
themes are Journal, Sticker Grid (贴纸格: Journal laid out as a grid) and Notebook Paper; a file with
the same name replaces one. Settings › Appearance picks a
theme, duplicates the current one into the folder, and lists any line that was skipped and why.

The end-to-end test is compiled into debug builds only. It posts mouse and key events to the app's own
window, so it needs no system permissions; its windows are clear and it never takes the focus, so a run
shows nothing on screen.

## Layout

```
Sources/Quipu
  App, ContentView      Where the app is put together; the window's three panes
  AppCommands           The menu bar
  AppModel              Selection and focus on top of the store
  TaskField             The add field, which tints the words the date parser read
  OpenAIDrafter         The requests that draft tasks from a text, change them and word a recap
  DraftCard             The drafts to edit, or to have AI change, before adding
  *View, TaskRow        Sidebar | task pane | detail or suggestions
  Sidebar*, SmartList   The sidebar: rows and what both layouts share, the grid layout, cards, drops
  MemoriesView          回忆: kept receipts and lists put away
  RecapView, Receipt    Making a receipt: its printer and motion, the receipt, the picture, printing
  Reminders, QuickAdd   Notifications; the ⌃⌥Space panel
  AttachmentFiles       The copies of attached files in the data directory
  DateText, DatePopover How a day, a time and a repeat read; the pop-up that picks a date
  Stage                 How windows come forward; the self-test swaps it to stay unseen
  ThemeStore, Journal   Theme and config files, hot reload; paper and sticker views
  SelfTest*, TestID     Debug-only end-to-end test: runner, driver, scenarios; control names
Resources/Info.plist    App bundle metadata
scripts/                Bundle building, icon drawing, self-test runner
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
