#!/bin/sh
# Builds build/Quipu.app. Run through `mise run macos:build`, which selects Xcode's toolchain.
set -eu
cd "$(dirname "$0")/.."

swift build -c release --product Quipu
binary="$(swift build -c release --show-bin-path)/Quipu"

app="build/Quipu.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$binary" "$app/Contents/MacOS/Quipu"
cp Resources/Info.plist "$app/Contents/Info.plist"

workdir="$(mktemp -d)"
trap 'rm -rf "$workdir"' EXIT
iconset="$workdir/AppIcon.iconset"
swift scripts/make-icon.swift "$iconset"
iconutil -c icns "$iconset" -o "$app/Contents/Resources/AppIcon.icns"

codesign --force --sign - "$app"
echo "Built $app"
