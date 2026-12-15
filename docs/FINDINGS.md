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
| `WLMyDay`, "Auto populate tasks in My Day" | Tasks due today are in My Day without being added; an option in the original, always on here |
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
  The next one is made once: un-ticking the task and completing it again makes no second one, and
  completed on two Macs it is one task, not two.
- Default on/off for settings, and the placement of the add-task bar at the bottom of the pane.
- The visual layout comes from class structure and familiarity with the app, not a pixel comparison.
- Date words beyond the original's: "12/25" is month/day; "25号" and "the 25th" are the next such day;
  "周末"/"weekend" is the coming Saturday (today at a weekend); "月底"/"end of month" is the last day;
  "下个月"/"next month" is the 1st. A before-word ("前", "之前") goes with the date it follows.
  An evening word alone ("tonight", "今晚", "明晚") is 20:00; a clock time that cannot be ("3:75pm")
  is left in the title and the rest is still read. "2026-12-25" is that day and "2026-12-25 15:00"
  (also with a T) that time; a date that does not exist stays in the title.
- Several tasks arriving at once (drafts added, a selection added to My Day, moved or dropped on a
  list) keep the order they had, whether new tasks go on top or at the bottom.
- Ticking a task from its row waits 0.6 s before it moves to Completed; a second click in that time
  takes the tick back. Deleting shows a toast with Undo for 5 s, which goes as soon as anything else
  changes, since its Undo would then undo the wrong thing.
- A task is in My Day when it was added to it today, or when it is due today (with no due date, when
  its reminder is today) and was not removed from My Day today. So the suggestions have no group for
  today.
- The lists outside groups and the groups share one order, the person's. A new list or group is made
  at once, untitled, where it will stay (a list made from the bar at the foot goes at the very
  bottom, as does a new group; one made in a group at its end), and opens with the same card as
  Edit…: Done or Return keeps it, and a list then waits in its add field for its first task; Revert
  or Escape takes it away again; a click elsewhere keeps it as it is. A list or a group dragged near
  a row's top or bottom edge lands where the line shows (a group only among the rows outside groups;
  the top edge of a group's row means before the group); onto the rest of a group's row a list goes
  in at the end, and a folded group opens after 0.6 s under it. Existing orders were not converted
  when this came in: groups numbered before it can show above the lists once, until dragged.
- All keeps its lists' groups in sidebar order. A sort chosen in All orders the tasks inside each group;
  with none chosen, each group keeps its own list's order.

Deliberate departures:

- AI drafting, which the original does not have: with an OpenAI key set, ⌘↩ in the add field sends
  its text to OpenAI, which drafts the task with its steps and notes; only separate goals become
  separate tasks. The drafts can be edited in place, or AI asked to change them (in the person's
  words or by a suggestion), each change undoable, before anything is added. Apart from sync for
  someone signed in, it is the one feature that sends the person's words off the Mac, so it stays off
  until a key is entered, and runs only
  when asked: ⌘↩, a suggestion or a typed change, each sending the text and the drafts as they are.
  Settings also asks OpenAI which models the key can use, sending only the key.
- A command line, `quipu`, which the original does not have, for changing many tasks at once and for
  Claude Code, whose skill it installs. It works on the same data on the Mac with the same rules, so a
  command does what the matching action in the app does: completing a repeating task makes its next
  one, adding with no list files into the inbox. Its views list open tasks, and done ones only in their
  own view. A batch is checked first and changes nothing if one id names no task; an id can be cut to
  its first characters, at least 4, when no other task starts the same way. Dates in its options are
  read by the add field's rules, but only a whole phrase counts: "next friday please" is refused, not
  half read. Its changes show in the open app within a second. One made while the app was changing
  the same data is made on top of the app's change, so neither is lost, and it empties undo in the
  app, as a change from another Mac does. Signed in, the app sends its changes on.
- Making lists and groups: the next list's sticker, with a plus on it, in a bar at the foot of the
  sidebar on the line of the add field makes a list, named and dressed on the card Edit… uses; new
  lists take shapes and colours in turn. Dropped on that bar, a list or a group goes
  to the very bottom, a list leaving its group. Sidebar rows show no ⋯: their menu is the right
  click. A list dropped onto the middle of another makes a group of the two in that list's place (onto
  a list in a group, it joins that group); Move list to › New group… makes one where the list was,
  after its group if it was in one; ungrouping leaves the lists where the group was. The inbox is
  built in like the smart lists and sits with them: it cannot be changed, duplicated, grouped or put
  away, only hidden, it takes no list, only tasks, and it hides when empty as they do. An empty group
  stays and shows only its next sticker.
- Picking several lists or groups, which the original does not have: a frame dragged from blank space,
  ⌘-click and ⇧-click pick lists, or groups, one kind at a time, and a picked row's menu, drag and look
  card act on all of them as one undo step. As in a file manager, a frame starts only from blank space,
  since a drag that starts on a row moves it, and a ⌘-click starts from the open list. Tasks are picked
  by a frame from the blank space under them too.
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
- Updates, which the original gets from the App Store: a build released from GitHub asks the
  repository's latest GitHub release whether it is newer, when asked from the menu and at most once a
  calendar day (at launch or when the day changes) unless turned off in Settings. It sends nothing
  about the person or their tasks. Not now only closes the notice; the next day's check shows it
  again, and there is no skipping a version. Builds are signed ad hoc, so a signature cannot say who
  made an update: it is trusted because the zip's SHA-256 matches the digest GitHub's API reports for
  the asset (a zip with no digest is never installed), and is installed only if its bundle id is this
  app's, its version is the release's and newer than the running one, and its signature is intact. Anything that fails leaves the app as it
  was. A copy that cannot replace itself (translocated, on a disk image, in a folder it cannot write)
  offers the release page instead.
- Sync, which the original does through a Microsoft account, is optional here and by invitation.
  Signing in is with GitHub, which tells the server the account's id and name and nothing else. Signed
  in, a person's groups, lists, tasks, steps and kept receipts are kept on the server and are the same
  on every Mac they sign in on; attachments and settings stay on the Mac. Changes meet a field at a
  time: two Macs changing different things about one task both keep theirs, and for the same thing the
  change that reaches the server last stands. Deleting wins over an edit made elsewhere, and undoing
  the deletion brings the row back. A task added to a list that was deleted elsewhere goes to the
  inbox; a step of a task deleted elsewhere goes with it. A change arriving from another Mac empties
  undo, since undoing would take that change back too. Signing in keeps what is on the Mac: what the
  server already has wins, the rest is added to the account, and the Mac's inbox becomes the
  account's. Signing out keeps everything on the Mac and stops there.
- The look is this app's own: a paper journal with die-cut stickers, not the original's photo and
  gradient list backgrounds. Per-list themes are gone. Each list has a sticker (shape and colour)
  instead, and its tasks are ticked with it, not in a circle: the sticker's dashed outline while a
  task is open, the sticker with a check once it is done (a step keeps a circle). The whole app
  follows one theme file (see `apps/macos/README.md`). Groups, plain folders in the original, get a
  colour and an icon too; the current list is marked with tape in its own colour rather than a
  system highlight.

## Left out

Needs a Microsoft account or service: sharing, Assigned to me, Flagged email, Planner.
Not attempted: rich-text notes (plain text here), Spotlight, widgets, Siri, AppleScript, a customisable
quick-add shortcut.
