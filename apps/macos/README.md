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

## Recap

⌘⇧P, or the receipt at the foot of the sidebar, looks back over a period: today, this week, this
month, this year or any two days. A little printer feeds out a receipt in the current theme: a title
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

Every list has a sticker, a shape in one of the five sticker colours (right-click it to change them).
A group is a folder sticker in a colour with an icon on it: click the folder, or right-click the group,
to change its name, colour and icon on a card; picks show at once and Revert takes them back. The lists
in a group hang from a rail in its colour; folded, their colours peek out of the folder as sheets and
the number is what is left to do in them. The current list wears a strip of tape in its own colour,
and the row under the pointer is shaded in pencil.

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
- `paper-line-color` and `paper-margin-color`
- `stickers = true|false` and `sticker-border`

A Ghostty theme has none of these keys, so it gets plain paper and flat stickers. The built-in themes
are Journal and Notebook Paper; a file with the same name replaces one. Settings › Appearance picks a
theme, duplicates the current one into the folder, and lists any line that was skipped and why.

The end-to-end test is compiled into debug builds only. It posts mouse and key events to the app's own
window, so it needs no system permissions, but a window does appear while it runs.

## Layout

```
Sources/Quipu
  AppModel              Selection and focus on top of the store
  TaskField             The add field, which tints the words the date parser read
  OpenAIDrafter         The requests that draft tasks from a text and change them
  DraftCard             The drafts to edit, or to have AI change, before adding
  *View, TaskRow        Sidebar | task pane | detail or suggestions
  RecapView, Receipt    The recap: its printer and motion, the receipt, the picture to share, printing
  SystemServices        Notifications, ⌃⌥Space quick add, Dock badge
  ThemeStore, Journal   Theme and config files, hot reload; paper and sticker views
  SelfTest              Debug-only end-to-end driver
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
| ⌘↩ | Draft tasks from the add field's text with AI | ⌘⇧P | Recap: print what was done |
