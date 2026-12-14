# What was learned from the original

Target: Microsoft To Do for Mac 2.177, the copy in `/Applications`, examined statically with
[REA](https://github.com/morluto/rea) 6.8.0 and plist/strings tools. The app was never launched and its
account data was never read. No Microsoft code, images, sounds or string tables were copied. This
repository records facts about behaviour and is written from scratch.

Recognised limits: REA's disassembly needs Hopper, Ghidra or IDA, none of which is installed, so these
findings come from metadata rather than function bodies. Where metadata says that something exists but
not exactly how it works, the behaviour here is a judgement call, marked below.

## Method

| REA command | What it gave |
| --- | --- |
| `inspect-native-dispatch-metadata` | Class, property and selector names for the app and `WLCore` |
| `decode-interface-builder` | Main menu key equivalents and actions, settings screens |
| `plutil` on `Localizable.strings` | The feature list, as worded in the UI |

## Findings and how they were used

| Evidence | Behaviour here |
| --- | --- |
| `WLTask.committedDayDate`, `postponedDayDate` | My Day is a per-task date, so it empties overnight. Removing a task records the day, which stops it being suggested or auto-added again that day |
| `WLMyDay`, "Auto populate tasks in My Day" | Optional auto-add of tasks due today |
| `WLSmartList.addedTasksAreImportant`, `dueDateForAddedTasks`, `listForNewTasksWithCore:` | Adding in Important stars, adding in Planned dues today, and smart lists file into the inbox |
| `WLOverdueBucket`, `WLTodayBucket`, `WLUpcomingBucket`, `WLCatchUpBucket`, `WLRecentlyAddedBucket`, `WLPastTasksBucket` | The suggestion groups |
| `WLExcludeCommittedTodayTasksFilter`, `WLExcludePostponedTodayTasksFilter`, `WLNoDuplicatedIDsFilter` | Suggestion exclusions |
| `WLPlannedSmartList.filterActionsWithCore:`, `WLGrouperByPlannedDate`, relative-date strings | Planned's filter and date groups |
| `WLGrouperByList` | All and Completed group by list |
| `WLNilTailSortDescriptor` | A missing due date sorts last in both directions |
| Sort strings | The sort options, including "Added to My Day" |
| `WLRecurrence` fields, `WLCustomRecurrencePickerView`, `WLDaysOfWeekPickerMac` | Repeat rules and the custom picker |
| `WLTaskStep.wl_promoteToTaskPermitted` | Promote step to task |
| `UngroupUseCase`, `WLDuplicateTaskFolderManager` | Ungroup keeps the lists; lists can be duplicated |
| `WLSearchViewController`, `search_from_*` strings | Results grouped by the field that matched |
| `WLQuickAddPanel`, `WLBadgeProxy`, `toggleStayInFront:` | Quick add, Dock badge modes, Stay in Front |
| `WLApplication.nib` connections | Keyboard shortcuts (see `apps/macos/README.md`) |
| `WLGeneralPreferenceView.nib`, `WLListsPreferenceViewController.nib` | Settings |
| `add_nlp_task_fre_*`, `settings_general_enable_nlp_datetime_title` | Date recognition in titles |

Judgement calls, where the metadata names a feature but not its exact rule:

- Which bucket wins when a task fits several suggestion groups.
- Completing a repeating task keeps it completed and creates the next one with its steps unticked.
- Default on/off for settings, and the placement of the add-task bar at the bottom of the pane.
- The visual layout comes from class structure and familiarity with the app, not a pixel comparison.
- Date words beyond the original's: "12/25" is month/day; "25号" and "the 25th" are the next such day;
  "周末"/"weekend" is the coming Saturday (today at a weekend); "月底"/"end of month" is the last day;
  "下个月"/"next month" is the 1st. A before-word ("前", "之前") goes with the date it follows.
  An evening word alone ("tonight", "今晚", "明晚") is 20:00; a clock time that cannot be ("3:75pm")
  is left in the title and the rest is still read.
- Several tasks arriving at once (drafts added, a selection added to My Day, moved or dropped on a
  list) keep the order they had, whether new tasks go on top or at the bottom.
- Ticking a task from its row waits 0.6 s before it moves to Completed; a second click in that time
  takes the tick back. Deleting shows a toast with Undo for 5 s, which goes as soon as anything else
  changes, since its Undo would then undo the wrong thing.
- A new list or group is named in a row where it will appear. Return makes it, and a list then opens
  ready for its first task; Escape drops it; a click elsewhere makes it with what was typed. A list
  dragged near a row's top or bottom edge lands where the line shows; onto a group's row it goes in at
  the end, and a folded group opens after 0.6 s under it.
- All keeps its lists' groups in sidebar order. A sort chosen in All orders the tasks inside each group;
  with none chosen, each group keeps its own list's order.

Deliberate departures:

- AI drafting, which the original does not have: with an OpenAI key set, ⌘↩ in the add field sends
  its text to OpenAI, which drafts the task with its steps and notes; only separate goals become
  separate tasks. The drafts can be edited in place, or AI asked to change them (in the person's
  words or by a suggestion), each change undoable, before anything is added. It is the one feature
  that sends anything off the Mac, so it stays off until a key is entered, and runs only when asked:
  ⌘↩, a suggestion or a typed change, each sending the text and the drafts as they are. Settings
  also asks OpenAI which models the key can use, sending only the key.
- Making lists and groups: the next list's sticker, with a plus on it, after the lists makes a
  list, and its shape and colour can be picked while naming it; new lists take shapes and colours in
  turn. A list dropped onto the middle of another makes a group of the two (onto a list in a group, it
  joins that group). The inbox sits with the smart lists, apart from the lists made: it never goes into
  a group and takes no list, only tasks. New groups go first among the groups. An empty group stays and
  shows only its next sticker.
- Memories (回忆), which the original does not have, is where finished things are kept: receipts kept
  from a recap, and lists put away. A list put away keeps its group and place but leaves the sidebar,
  My Day, the smart lists, the suggestions, the badge and the reminders; search still finds it (in its
  own group), recaps still count it, and in Memories it is read-only until put back. A kept receipt is
  the receipt as printed, so it does not change with its tasks. A recap keeps nothing unless kept.
- Themes change only the look, never what a click or drag does: `sidebar = grid` lays the same lists
  out as stickers in a grid.
- Recap, which the original does not have: the tasks completed in a period, printed as a receipt in
  the current theme, made to be shared. It counts a task on the day it was completed; a repeating
  task leaves one done copy per time, so each counts. Steps have no completion time and count with
  their task. A period is compared with the same days a month or a year back for those, else with as
  many days just before. With a key, its words are written from every task in full (steps and notes
  included, nothing capped), which sends them to OpenAI; Settings says so, the recap itself does not
  mention AI.
- The look is this app's own: a paper journal with die-cut stickers, not the original's photo and
  gradient list backgrounds. Per-list themes are gone. Each list has a sticker (shape and colour)
  instead, and its tasks are ticked with it, not in a circle: the sticker's dashed outline while a
  task is open, the sticker with a check once it is done (a step keeps a circle). The whole app
  follows one theme file (see `apps/macos/README.md`). Groups, plain folders in the original, get a
  colour and an icon too; the current list is marked with tape in its own colour rather than a
  system highlight.

## Left out

Needs a Microsoft account or service: sign-in and sync, sharing, Assigned to me, Flagged email, Planner.
Not attempted: rich-text notes (plain text here), Spotlight, widgets, Siri, AppleScript, a customisable
quick-add shortcut.
