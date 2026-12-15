#!/bin/sh
set -eu
cd "$(dirname "$0")/../../.."

version="$1"
notes="$(awk -v heading="## $version" '
    index($0, heading) == 1 && (length($0) == length(heading) || substr($0, length(heading) + 1, 1) == " ") { found = 1; next }
    found && /^## / { exit }
    found && !started && /^[[:space:]]*$/ { next }
    found { started = 1; print }
' CHANGELOG.md)"
if [ -z "$notes" ]; then
    echo "CHANGELOG.md has no section for $version" >&2
    exit 1
fi
printf '%s\n' "$notes"
