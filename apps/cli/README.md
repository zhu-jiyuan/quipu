# quipu, the command line

Reads and changes the tasks, lists and groups of the Quipu app on this Mac from Terminal, many at a time,
and lets Claude Code do the same through its skill. It comes inside the app
(`Quipu.app/Contents/Helpers/quipu`), and the installer in the [README](../../README.md#install) links it
into `~/.local/bin`.

```sh
quipu tasks my-day                          # what is in My Day
quipu add "Call the bank tomorrow 3pm #home"
printf '%s\n' "Book flights" "Pack" | quipu add - --list Trip
quipu tasks planned --json | jq -r '.[] | select(.due != null and .due < "2026-12-15") | .id' | quipu edit - --due today
quipu tasks my-day | quipu done -           # complete everything in My Day
quipu lists group Flights Hotels --name Trip
quipu lists edit Flights Hotels --color sage --shape cloud
quipu groups ungroup Trip                   # the lists stay where the group was
quipu help                                  # every command and option
```

A task is named by its id, or its first characters (at least 4); `-` reads ids from standard input, the
first word of each line, so the output of one command feeds the next. A list or a group is named by its
name or id. A batch is checked before anything changes; the inbox is built in, so the list commands refuse
it. `--json` gives every field, with full ids; `--data-dir PATH` works on other data than the app's.

## How it shares the app's data

It opens the same SQLite file as the app and changes it through the same store, so a command does what
the matching action in the app does. The open app notices within a second and shows the change. If both
change the data at once, the later one is made on top of the other, so neither is lost; undo in the app
is emptied then, as for a change from another Mac. When the app is signed in, what `quipu` changes is
recorded for sync, and the app sends it to the other Macs: `quipu` never talks to the server itself.

## Claude Code

`quipu skill install` writes the skill to `~/.claude/skills/quipu/SKILL.md`; `quipu skill` prints it.
Claude Code then uses `quipu` when asked about tasks and to-dos. Running the installer again refreshes an
installed skill.

## Development

| Task | What it does |
| --- | --- |
| `mise run cli:test` | Runs the tests |
| `swift run --package-path apps/cli quipu --data-dir apps/macos/build/demo-data tasks` | Tries it on the demo data |
| `mise run cli:clean` | Removes the build cache |

Without `--data-dir`, a `quipu` built here, by `swift run` or inside Quipu Dev, reads Quipu Dev's data.

```
Sources/QuipuCommands
  Quipu        One run: the options, the command, what it prints and its exit status; the usage text
  Session      The commands, each through the store
  Arguments    Options, and which each command takes
  Printer      Text lines and --json
  Skill        The SKILL.md for Claude Code
Sources/quipu  The executable: the standard data folder, standard input and output
```

Exit status: 0 done, 1 something named was not found or could not be changed, 2 the command was wrong.
