# TodoCore

The app's logic in Swift, with no UI. Run its tests with `mise run core:test`.

```
Models          Value types; the whole document is one struct
TodoStore       Every change goes through mutate(): undo + SQLite diff
Queries, Recap  Smart lists, sorting, planned buckets, suggestions, search; what was done in a period
AppSettings     The settings file, read with defaults for what it lacks
DateParser      "by Friday 3pm", "周五下午3点"
TaskDraft       A task before it is added, with where each detail was read
*Prompt         What is asked of the AI to draft tasks and to word a recap, and the reading of its answer
ThemeFile       Theme and config files
Release         GitHub's latest release: versions, the download, whether a bundle is the update
Sync*           What is synced as JSON rows, what the server is owed, merging its answers, sending rounds
Account         The session in account.json: whose data this is on the server
Database        SQLite with migrations; a write is planned under the lock, on what another program wrote
```
