#!/usr/bin/env bash
# Generates plain Lua from every .tl file in the mods' publishable folders into ./.build (gitignored), for
# the test runners. Syntax is checked; engine types are not (that is tools/typecheck.sh). Needs only tl.
set -euo pipefail
cd "$(dirname "$0")/.."
# Generating Lua needs no game declarations, so the stand-ins in ci/stubs are enough (and CI has no game).
export TL_STUBS=1
rm -rf .build
while IFS= read -r src; do
  out=".build/${src%.tl}.lua"
  mkdir -p "$(dirname "$out")"
  tools/tl.sh gen "$src" -o "$out" > /dev/null
done < <(find mods -name '*.tl' ! -name '*.d.tl' -not -path 'mods/*/tealdef/*' | sort)
echo "built $(find .build -name '*.lua' | wc -l | tr -d ' ') files into .build"
