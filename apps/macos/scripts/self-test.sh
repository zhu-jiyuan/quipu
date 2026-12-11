#!/bin/sh
set -eu
cd "$(dirname "$0")/.."

only=""
while [ $# -gt 0 ] && [ "${1#-}" = "$1" ]; do
    only="$only${only:+,}$1"
    shift
done
out=build/self-test
data="$(mktemp -d)"
trap 'rm -rf "$data"' EXIT
rm -rf "$out"

swift build --product Quipu
# The scenarios start without a key.
env -u OPENAI_API_KEY "$(swift build --show-bin-path)/Quipu" --self-test "$out" ${only:+--only "$only"} --data-dir "$data" --seed-demo "$@"
