#!/bin/sh
# Runs the end-to-end test in a debug build against a throwaway data directory.
# Run through `mise run macos:self-test`, which selects Xcode's toolchain.
# Usage: mise run macos:self-test [OUTDIR] [extra app arguments, e.g. -AppleLanguages "(zh-Hans)"]
set -eu
cd "$(dirname "$0")/.."

out="${1:-build/self-test}"
[ $# -gt 0 ] && shift
data="$(mktemp -d)"
trap 'rm -rf "$data"' EXIT
rm -rf "$out"

swift build --product Quipu
# The scenario starts without a key.
env -u OPENAI_API_KEY "$(swift build --show-bin-path)/Quipu" --self-test "$out" --data-dir "$data" --seed-demo "$@"
