#!/usr/bin/env bash
# Checks `scripts/staging.sh log <file>` against a made-up sample in the game's log format.
set -euo pipefail
cd "$(dirname "$0")/.."
sample=tools/fixtures/game-log-sample.txt
rc=0
out=$(scripts/staging.sh log "$sample") || rc=$?
[ "$rc" -eq 1 ] || { echo "FAIL log: expected exit 1, got $rc"; exit 1; }
want() { printf '%s\n' "$out" | grep -qF -- "$1" || { echo "FAIL log: output lacks: $1"; exit 1; }; }
unwant() { ! printf '%s\n' "$out" | grep -qF -- "$1" || { echo "FAIL log: output has: $1"; exit 1; }; }
want "module 'urban_development.config' not found"
want "demand.lua (2): chunk"
want "In function: CheckedCall"
want "LineOfCredit_Draw failed"
want "Most likely caused by this mod"
unwant "other_mod"
unwant "unrelated warning"
unwant "Starting;"
unwant "Normal shutdown"
unwant "loaded-mods list"
echo "ok   log: shows our mods' exceptions, errors and blame lines, and no other noise"
