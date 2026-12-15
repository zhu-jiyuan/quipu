# Quipu

Named after the quipu, the knotted cords the Inca kept records with.

A to-do app that recreates the behaviour of Microsoft To Do: My Day and its suggestions, smart lists,
steps, reminders, repeating tasks and natural-language dates. It keeps everything locally and needs no
account; signing in with GitHub, by invitation, also keeps lists and tasks the same on every Mac through a
sync server, which has a repository of its own. It is an
independent project, not affiliated with Microsoft, and contains none of Microsoft's code, images or sounds.

## Install

On a Mac with Apple silicon and macOS 14 or later, in Terminal:

```sh
curl -fsSL https://raw.githubusercontent.com/zhu-jiyuan/quipu/main/apps/macos/scripts/install.sh | sh
```

This puts the latest release in Applications and opens it, and the `quipu` command in `~/.local/bin`.
Run again, it replaces that copy with the latest, though Quipu also updates itself. A release can be
downloaded from its page as well, but macOS refuses a copy that a browser downloaded until it is
allowed in System Settings: [apps/macos/README.md](apps/macos/README.md#releases-and-updates) says how.

`quipu` reads and changes the same tasks from Terminal, many at a time (`quipu help` shows how), and
`quipu skill install` lets Claude Code manage them through it: see [apps/cli](apps/cli/README.md).

## Repository

```
apps/macos            Native macOS app
apps/cli              The quipu command, and its Claude Code skill
packages/core-swift   Logic shared by Swift apps: no UI, unit tested
docs/                 How the original's behaviour was worked out
mise.toml             Every task
```

## Start

[mise](https://mise.jdx.dev) runs the tasks, with Xcode's toolchain.

```sh
mise trust
mise run macos:run
```

A build made here is Quipu Dev: a dev sticker on its icon, and data of its own, apart from the Quipu you
use.

| Task | What it does |
| --- | --- |
| `mise tasks` | Lists every task |
| `mise run build` | Builds every app |
| `mise run test` | Runs every unit test suite |
| `mise run clean` | Removes build caches and test output in every project |

Tasks are named `<project>:<action>`. See each project's README for its own.

## Releases

Pushing a tag such as `v1.2.0` builds the macOS app on GitHub Actions and publishes it as a GitHub
Release ([.github/workflows/release.yml](.github/workflows/release.yml)). Its notes are the tag's
message (`git tag -a v1.2.0 --cleanup=whitespace -F notes.md`), or, for a tag without one, the subjects
of the commits since the tag before; Quipu shows them too when it finds the version. Released copies check that repository for updates and install them; [apps/macos/README.md](apps/macos/README.md) says how, and
what to do the first time a downloaded copy is opened.

## Adding a platform

Put the app in `apps/<platform>`, add its `<platform>:*` tasks to `mise.toml`, and add those to the
repository-wide `build`, `test` and `clean` tasks. Code shared by several apps goes in `packages/`.

[docs/FINDINGS.md](docs/FINDINGS.md) lists the behaviour a new platform should match.
