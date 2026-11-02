# TodoCore

The app's logic in Swift, with no UI. Run its tests with `mise run core:test`.

```
Models      Value types; the whole document is one struct
TodoStore   Every change goes through mutate(): undo + SQLite diff
Queries     Smart lists, sorting, planned buckets, suggestions, search
DateParser  "by Friday 3pm", "周五下午3点"
Database    SQLite with migrations
```
