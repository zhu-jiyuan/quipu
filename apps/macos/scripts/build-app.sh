#!/bin/sh
set -eu
cd "$(dirname "$0")/.."

version="${QUIPU_VERSION:-}"
if [ -n "$version" ] && ! printf '%s\n' "$version" | grep -Eqx '[0-9]+(\.[0-9]+){0,2}'; then
    echo "QUIPU_VERSION must be up to three numbers with dots, such as 1.2.0, not: $version" >&2
    exit 1
fi

swift build -c release --product Quipu
binary="$(swift build -c release --show-bin-path)/Quipu"

app="build/Quipu.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$binary" "$app/Contents/MacOS/Quipu"
cp Resources/Info.plist "$app/Contents/Info.plist"
if [ -n "$version" ]; then
    plutil -replace CFBundleShortVersionString -string "$version" "$app/Contents/Info.plist"
    plutil -replace CFBundleVersion -string "$version" "$app/Contents/Info.plist"
fi
if [ -n "${QUIPU_REPOSITORY:-}" ]; then
    plutil -replace QuipuRepository -string "$QUIPU_REPOSITORY" "$app/Contents/Info.plist"
fi
if [ -n "${QUIPU_SYNC_SERVER:-}" ]; then
    plutil -replace QuipuSyncServer -string "$QUIPU_SYNC_SERVER" "$app/Contents/Info.plist"
fi

workdir="$(mktemp -d)"
trap 'rm -rf "$workdir"' EXIT
iconset="$workdir/AppIcon.iconset"
swift scripts/make-icon.swift "$iconset"
iconutil -c icns "$iconset" -o "$app/Contents/Resources/AppIcon.icns"

codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
echo "Built $app"
