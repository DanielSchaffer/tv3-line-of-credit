#!/usr/bin/env bash
# Type-checks every .tl file of the mods against the game's declarations (see tlconfig.lua).
# TL_STUBS=1 uses the stand-ins in ci/stubs instead of an installed game.
set -euo pipefail
cd "$(dirname "$0")/.."
files=()
while IFS= read -r f; do files+=("$f"); done < <(find mods -name '*.tl' ! -name '*.d.tl' -not -path 'mods/*/tealdef/*' | sort)
out=$(tools/tl.sh check "${files[@]}" 2>&1) || { echo "$out"; exit 1; }
if echo "$out" | grep -q "[1-9][0-9]* errors\?:\|error:"; then echo "$out"; exit 1; fi
echo "type check passed: ${#files[@]} files"
