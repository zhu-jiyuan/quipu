# Todo With Me for macOS

A native SwiftUI and AppKit app, built on [`TodoCore`](../../packages/core-swift).
Requires macOS 14+ and Xcode. Run the tasks below from anywhere in the repository.

| Task | What it does |
| --- | --- |
| `mise run macos:run` | Builds and opens the app |
| `mise run macos:demo` | Builds and opens it with sample data in `build/demo-data` |
| `mise run macos:build` | Builds `build/Todo With Me.app` |
| `mise run macos:self-test` | Runs the end-to-end test; screenshots go to `build/self-test` |
| `mise run macos:clean` | Removes the build cache and test output, keeping the built app |

Data lives in `~/Library/Application Support/TodoWithMe`.

The end-to-end test is compiled into debug builds only. It posts mouse and key events to the app's own
window, so it needs no system permissions, but a window does appear while it runs.

## Layout

```
Sources/TodoWithMe
  AppModel              Selection and focus on top of the store
  *View, TaskRow        Sidebar | task pane | detail or suggestions
  SystemServices        Notifications, ⌃⌥Space quick add, Dock badge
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
