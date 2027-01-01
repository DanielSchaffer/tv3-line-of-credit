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
want "TUPG ERROR the freight reading failed"
want "=[C](-1): forEachEntityWithComponent"
[ "$(printf '%s\n' "$out" | grep -c '^== 2 times')" -eq 2 ] || { echo "FAIL log: repeats are not grouped"; exit 1; }
[ "$(printf '%s\n' "$out" | grep -c '^TDIST PROBLEM')" -eq 1 ] || { echo "FAIL log: a repeat is printed again"; exit 1; }
unwant "TGROW option"
unwant "TGROW tick"
unwant "TUPG town"
unwant "other_mod"
unwant "unrelated warning"
unwant "Starting;"
unwant "Normal shutdown"
unwant "loaded-mods list"
good=$(mktemp)
trap 'rm -f "$good"' EXIT
head -n 1 "$sample" > "$good"
clean=$(scripts/staging.sh log "$good") || { echo "FAIL log: a clean log fails"; exit 1; }
printf '%s\n' "$clean" | grep -q "^no errors" || { echo "FAIL log: a clean log is not reported as clean"; exit 1; }
echo "ok   log: shows our mods' exceptions, errors, caught errors and blame lines, groups repeats, no other noise"
