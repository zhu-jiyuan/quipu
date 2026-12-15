#!/bin/sh
set -eu

repository="zhu-jiyuan/quipu"
app="/Applications/Quipu.app"

if [ "$(uname -sm)" != "Darwin arm64" ]; then
    echo "Quipu needs a Mac with Apple silicon." >&2
    exit 1
fi
if [ "$(sw_vers -productVersion | cut -d. -f1)" -lt 14 ]; then
    echo "Quipu needs macOS 14 or later." >&2
    exit 1
fi

zip="$(curl -fsSL "https://api.github.com/repos/$repository/releases/latest" | grep -o 'https://[^"]*\.zip' | head -1)"
if [ -z "$zip" ]; then
    echo "No release of Quipu was found at github.com/$repository." >&2
    exit 1
fi

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
curl -fL --progress-bar "$zip" -o "$work/Quipu.zip"
ditto -x -k "$work/Quipu.zip" "$work"

# Only the installed copy is stopped, not one run from a build folder.
pkill -f "^$app/Contents/MacOS/Quipu" || true
rm -rf "$app"
ditto "$work/Quipu.app" "$app"

mkdir -p "$HOME/.local/bin"
ln -sf "$app/Contents/Helpers/quipu" "$HOME/.local/bin/quipu"
if [ -f "$HOME/.claude/skills/quipu/SKILL.md" ]; then
    "$app/Contents/Helpers/quipu" skill install >/dev/null
fi

echo "Installed $(basename "$zip" .zip) in Applications, and the quipu command in ~/.local/bin."
case ":$PATH:" in
    *":$HOME/.local/bin:"*) ;;
    *) echo "Add ~/.local/bin to PATH to run quipu by name." ;;
esac
if [ ! -f "$HOME/.claude/skills/quipu/SKILL.md" ]; then
    echo "To let Claude Code manage your tasks with it: quipu skill install"
fi
open "$app"
