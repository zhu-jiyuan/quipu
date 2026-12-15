enum Skill {
    static let text = #"""
        ---
        name: quipu
        description: Read and change the user's to-do list in Quipu, the to-do app on this Mac, with the quipu command - what is in My Day, what is due or overdue, adding one task or many, completing, rescheduling, moving or deleting them, and organizing lists and groups. Use whenever the user asks about their tasks, to-dos or plans for today or the week, or asks to put something on their list, even if they do not name Quipu.
        ---

        # Quipu

        `quipu` works on the same data as the Quipu app on this Mac: a change shows in the open app within a
        second, and reaches the user's other Macs through the app's sync. `quipu help` lists every command and
        option. If `quipu` is not found, Quipu is not installed on this Mac; its install command is in the
        README of github.com/zhu-jiyuan/quipu.

        Read with `--json`. Every task has its full `id`, `title`, `list` (`id`, `title`), `completed`,
        `completedAt`, `important`, `myDay`, `due` (`YYYY-MM-DD`), `reminder`, `repeats`, `tags`, `note`,
        `steps` and `addedAt`; a field with nothing in it is `null`. Change a task only by its id, never by a
        title alone.

        ## Look

        | Command | Gives |
        | --- | --- |
        | `quipu tasks my-day --json` | What the user plans to do today |
        | `quipu tasks planned --json` | Open tasks with a due day or a reminder, the earliest first |
        | `quipu tasks --json` | Every open task, list by list |
        | `quipu tasks important --json` | Starred open tasks |
        | `quipu tasks completed --json` | Done tasks, the latest first |
        | `quipu tasks --list "Work" --json` | One list's open tasks |
        | `quipu tasks --search "dentist" --json` | Tasks whose title, steps, note or tags contain the text |
        | `quipu show ID --json` | One task in full |
        | `quipu lists --json` | Lists in sidebar order: `id`, `title`, `group` (its name), `open`, `color`, `shape` |
        | `quipu groups --json` | Groups: `id`, `name`, `color`, `icon` and their `lists` (`id`, `title`) |

        A task is overdue when its `due` is before today and it is not `completed`.

        ## Change

        | Command | Does |
        | --- | --- |
        | `quipu add "Call the bank tomorrow 3pm #home"` | Adds a task. Dates, times, repeats (`every monday`) and `#tags` in the text are read as the app reads them; the rest is the title |
        | `quipu add "Pay rent" --due 2026-12-25 --remind "2026-12-25 09:00" --list Home --my-day --important --note "…" --step "…" --step "…"` | Adds a task with its details given exactly |
        | `printf '%s\n' "Book flights" "Pack" \| quipu add - --list Trip` | Adds a task for each line, all with the options given |
        | `quipu done ID…` / `quipu reopen ID…` | Completes, or reopens. Completing a repeating task makes its next one |
        | `quipu edit ID… --due friday` | Changes `--due` and `--remind` (`none` clears either), `--title` (one task at a time), `--note`, `--important` / `--not-important`, `--my-day` / `--not-my-day` |
        | `quipu move ID… --to "List"` | Moves to another list |
        | `quipu delete ID…` | Deletes, with the steps |
        | `quipu lists add "Name" --group "Group"` | Makes a list, in a group if one is named; `-` in place of the name makes one for each line of standard input |
        | `quipu lists edit LIST… --color pink --shape star` | Changes the look of lists; `--name` renames one |
        | `quipu lists move LIST… --to "Group"` | Puts lists into a group; `--to none` takes them out |
        | `quipu lists group LIST… --name "Group"` | Makes a new group of the lists, where the first one was |
        | `quipu lists put-away LIST…` / `quipu lists delete LIST…` | Puts lists away in Memories, or deletes them with their tasks |
        | `quipu groups edit GROUP… --color sage --icon leaf` / `quipu groups ungroup GROUP…` | Changes the look of groups (`--name` renames one), or takes them apart, their lists staying in place |

        `--due` takes a day and `--remind` a day and time: `2026-12-25`, `2026-12-25 15:00`, or words such as
        `tomorrow`, `next friday`, `friday 3pm`, `周五下午3点`. A list or a group is named by its name, case
        aside, or by its id; `inbox` is the list tasks go to when no list is named. It is built in, so the list
        commands refuse it. Colours are `butter`, `pink`, `blue`, `sage` and `coral`; shapes `circle`,
        `square`, `heart`, `star` and `cloud`; a wrong icon name gets the list of icons.

        In place of ids, `-` reads them from standard input, the first word of each line, so commands chain:

        ```sh
        quipu tasks my-day | quipu done -
        quipu tasks planned --json | jq -r --arg today "$(date +%F)" '.[] | select(.due != null and .due < $today) | .id' | quipu edit - --due today
        ```

        A batch is checked before anything changes: if one id names no task, or one name no list or group,
        nothing changes.

        ## Care

        - Ask before deleting, and before changing tasks the user did not point at. When a change touches more
          than a few tasks, show them first.
        - Deleting a list deletes its tasks too: say how many, and ask. Putting lists away in Memories keeps
          them, out of sight; ask before that as well.
        - Adding, completing or moving what the user asked for needs no confirmation.
        - Each command prints the tasks as they are after it; tell the user in a line or two what changed.

        """#
}
