# Changelog

What each release of Quipu brings, the newest first. A version's section is the text of its GitHub
release and of the card Quipu shows when that version is out, so it is written for the people using
Quipu. Releasing a version needs its section here.

## 0.0.5 — 2026-12-15

**New**

- Put lists and groups in any order. Drag a group by its row to anywhere among your lists, and drop a
  list near the top edge of a group's row to put it just before the group.

**Changed**

- Tasks due today are in My Day without being added. Remove one and it stays out for the rest of the
  day. The "Auto populate tasks in My Day" setting is gone.
- New list sits at the foot of the sidebar, on the line of the add field. Click it or press ⌘L and name
  the list right there; the list goes at the very bottom, and so does a new group.
- A group made by dropping a list onto another, or with Move list to › New group…, takes that list's
  place, and Ungroup lists leaves the lists where the group was.
- A list or a group dropped on New list goes to the very bottom; a list leaves its group on the way.
- Sidebar rows no longer show ⋯ under the pointer, so the count stays put. Right-click a row for its
  menu.

**Upgrading**

Groups made before 0.0.5 can show above your lists after the update. Drag them where you want them;
the order you set then stays.

## 0.0.4 — 2026-12-15

**New**

- `quipu`, a command line for your tasks, to look through them and change many at once from Terminal.
  - `quipu tasks` lists the open tasks of My Day, Important, Planned or All, or the done ones;
    `--list` shows one list and `--search` finds text in titles, steps, notes and tags.
  - `quipu add` adds a task and reads its dates, times, repeats and #tags the way the add field does.
    `--due`, `--remind`, `--list`, `--my-day`, `--important`, `--note` and `--step` set them exactly,
    and `quipu add -` makes a task of each line it is given.
  - `quipu done`, `reopen`, `edit`, `move` and `delete` change any number of tasks at once, named by
    their ids or the first few characters of them. Given `-`, they take the ids another command printed:
    `quipu tasks my-day | quipu done -` completes all of My Day. If one id names no task, nothing
    changes.
  - `--json` gives every field of every task, for scripts and other programs. `quipu help` shows all
    of it.
- A skill for Claude Code. After `quipu skill install`, Claude Code answers questions about your tasks
  and changes them through `quipu`, and asks before it deletes anything.
- The installer puts `quipu` in `~/.local/bin`, and refreshes the Claude Code skill if it is installed.

**Changed**

- Quipu shows what another program on the Mac, such as `quipu`, changes within a second, without a
  restart. If both change your tasks at the same moment, the later change is made on top of the
  earlier one, so neither is lost. Undo starts over after such a change, as it does after one from
  another Mac.
- The add field reads dates written as 2026-12-25, and times as 2026-12-25 15:00.

**Upgrading**

Quipu updates itself to 0.0.4, but only the installer puts `quipu` in `~/.local/bin`: to use it, run
the install command from the README once more.

## 0.0.3 — 2026-12-15

**New**

- Install from Terminal with one command, with nothing to allow in System Settings:
  `curl -fsSL https://raw.githubusercontent.com/zhu-jiyuan/quipu/main/apps/macos/scripts/install.sh | sh`.
  It checks for Apple silicon and macOS 14 or later, puts the latest Quipu in Applications in place of
  an older copy, and opens it.
- Each release also comes as a disk image, to drag Quipu into Applications. The zip stays, for
  Quipu's own updates.

**Note**

Quipu is not notarized by Apple, so macOS refuses a copy that a browser downloaded, disk image or zip,
the first time it is opened. Allow it once in System Settings › Privacy & Security › Open Anyway, or
install with the command above.

## 0.0.2 — 2026-12-15

**New**

- Sign in with GitHub, in Settings › General › Account, and your lists are the same on every Mac you
  sign in on. Accounts are by invitation. GitHub tells the server your account's id and name, and
  nothing else.
- Groups, lists, tasks, steps and kept receipts sync. Attachments and settings stay on each Mac.
- A change made here reaches the server within a couple of seconds. One made on another Mac shows
  within half a minute, or as soon as Quipu comes to the front.
- When two Macs change different things about a task, both keep theirs; when they change the same
  thing, the change that reaches the server last stands. Deleting wins over an edit made elsewhere, and
  undoing the deletion brings the task back.
- Signing in keeps what is on the Mac and adds it to the account. Signing out keeps everything on the
  Mac and stops syncing.
- Undo starts over when a change arrives from another Mac, since undoing would take that change back
  too.

## 0.0.1 — 2026-12-15

The first release of Quipu, a to-do app for the Mac.

**In it**

- My Day, with suggestions from what is overdue, due soon or recently added; Important, Planned, All
  and Completed.
- Lists, each with its sticker, and groups with a colour and an icon. Drop a list onto another to make
  a group of the two.
- Tasks with steps, notes, reminders, repeats, attachments and #tags. A repeating task, once done,
  makes its next one.
- An add field that reads dates and times in English and Chinese ("next Friday 3pm", "周五下午3点") and
  marks the words it read.
- With an OpenAI key, ⌘↩ in the add field drafts tasks from a longer text, which you can edit, or have
  changed, before adding them.
- A receipt of what you got done in a period, to keep, save as a picture, share or print.
- 回忆 (Memories), where kept receipts and finished lists are put away.
- Themes from plain files in Ghostty's syntax, with Journal, Sticker Grid and Notebook Paper built in.
- Quick add from anywhere with ⌃⌥Space, a badge on the Dock icon and an icon in the menu bar.
- Updates: once a day Quipu asks GitHub whether a newer release is out, and installs it when you say
  so, after checking the download.
