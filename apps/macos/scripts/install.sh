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
echo "Installed $(basename "$zip" .zip) in Applications."
open "$app"
