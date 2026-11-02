#!/bin/sh
# Builds build/Todo With Me.app. Run through `mise run macos:build`, which selects Xcode's toolchain.
set -eu
cd "$(dirname "$0")/.."

swift build -c release --product TodoWithMe
binary="$(swift build -c release --show-bin-path)/TodoWithMe"

app="build/Todo With Me.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$binary" "$app/Contents/MacOS/TodoWithMe"
cp Resources/Info.plist "$app/Contents/Info.plist"

workdir="$(mktemp -d)"
trap 'rm -rf "$workdir"' EXIT
iconset="$workdir/AppIcon.iconset"
swift scripts/make-icon.swift "$iconset"
iconutil -c icns "$iconset" -o "$app/Contents/Resources/AppIcon.icns"

codesign --force --sign - "$app"
echo "Built $app"
