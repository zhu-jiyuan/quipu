#!/bin/sh
set -eu
cd "$(dirname "$0")/.."

version="${QUIPU_VERSION:-}"
if [ -n "$version" ] && ! printf '%s\n' "$version" | grep -Eqx '[0-9]+(\.[0-9]+){0,2}'; then
    echo "QUIPU_VERSION must be up to three numbers with dots, such as 1.2.0, not: $version" >&2
    exit 1
fi
if [ -n "$version" ]; then
    name=Quipu sticker=
else
    name="Quipu Dev" sticker=dev
fi

swift build -c release --product Quipu
binary="$(swift build -c release --show-bin-path)/Quipu"
swift build -c release --package-path ../cli --product quipu
command="$(swift build -c release --package-path ../cli --show-bin-path)/quipu"

app="build/$name.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Helpers"
cp "$binary" "$app/Contents/MacOS/Quipu"
cp "$command" "$app/Contents/Helpers/quipu"
cp Resources/Info.plist "$app/Contents/Info.plist"
if [ -n "$version" ]; then
    plutil -replace CFBundleShortVersionString -string "$version" "$app/Contents/Info.plist"
    plutil -replace CFBundleVersion -string "$version" "$app/Contents/Info.plist"
else
    plutil -replace CFBundleName -string "$name" "$app/Contents/Info.plist"
    plutil -replace CFBundleDisplayName -string "$name" "$app/Contents/Info.plist"
    plutil -replace CFBundleIdentifier -string me.quipu.app.dev "$app/Contents/Info.plist"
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
swift scripts/make-icon.swift "$iconset" $sticker
iconutil -c icns "$iconset" -o "$app/Contents/Resources/AppIcon.icns"

codesign --force --sign - "$app/Contents/Helpers/quipu"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
echo "Built $app"
