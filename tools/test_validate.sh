#!/usr/bin/env bash
# Checks scripts/validate.sh against a fake game program (tools/fixtures/fake-transport-fever.sh). Never starts the game.
set -uo pipefail
cd "$(dirname "$0")/.."
ROOT=$PWD
T=$(mktemp -d "${TMPDIR:-/tmp}/tf3-validate-test.XXXXXX")
trap 'rm -rf "$T"' EXIT
GAME="$T/Game Dir/Transport Fever 3"       # spaces on purpose
AREA="$T/user data/local/staging_area"
mkdir -p "$GAME" "$AREA" "$T/user data/local/crash_dump"
cp tools/fixtures/fake-transport-fever.sh "$GAME/FakeTransportFever3"
ln -s "$ROOT/mods/town-rci/danielschaffer_town_rci" "$AREA/danielschaffer_town_rci"
LOG="$T/user data/local/crash_dump/stdout.txt"
export TF3_BIN_NAME=FakeTransportFever3 TF3_DIR="$GAME" TF3_STAGING_AREA="$AREA" TF3_VALIDATE_BACKUP_DIR="$T/backups"
export TF3_VALIDATE_POLL=0.1 TF3_VALIDATE_TIMEOUT=20 TF3_VALIDATE_GRACE=2 FAKE_LOG="$LOG" FAKE_ARGS="$T/args"

fail() { echo "FAIL validate: $1"; [ -z "${out:-}" ] || printf '%s\n' "$out" | sed 's/^/  | /'; exit 1; }
run() { rc=0; out=$(scripts/validate.sh "$@" 2>&1) || rc=$?; }
expect_rc() { [ "$rc" -eq "$1" ] || fail "$2: expected exit $1, got $rc"; }
expect_out() { printf '%s\n' "$out" | grep -qF -- "$1" || fail "output lacks: $1"; }
gone() { ! ps -axo args= | grep -F "$GAME/FakeTransportFever3" | grep -vq grep || fail "$1: the fake game program is still running"; }

echo "previous game run" > "$LOG"
FAKE_MODE=pass run
expect_rc 0 pass; expect_out "VALIDATION PASSED"; expect_out "copied the current game log"
expect_out "Do not click anything"
grep -qx "StagingArea,danielschaffer_town_rci" "$T/args" || fail "pass: wrong --validate argument"
! grep -q -- "--and-cook" "$T/args" || fail "pass: --and-cook was passed"
grep -qx "previous game run" "$T/backups"/stdout-*.txt || fail "pass: log was not copied"
gone pass
echo "ok   validate: pass exits 0, copies the log, passes StagingArea,<modId>, stops the game program"

FAKE_MODE=warn run
expect_rc 0 warn; expect_out "fake warning"
echo "ok   validate: pass with warnings exits 0 and shows the messages"

FAKE_MODE=fail run
expect_rc 1 fail; expect_out "VALIDATION FAILED"; expect_out "fake error"; gone fail
echo "ok   validate: failure exits 1 and shows the messages"

FAKE_MODE=slow-json run
expect_rc 1 slow-json; expect_out "late"
echo "ok   validate: a half-written report is not taken as the result"

FAKE_MODE=hang TF3_VALIDATE_TIMEOUT=2 run
expect_rc 3 hang; expect_out "TIMEOUT"; gone hang
echo "ok   validate: no result times out with exit 3 and the game program is stopped"

FAKE_MODE=hang FAKE_IGNORE_TERM=1 TF3_VALIDATE_TIMEOUT=1 run
expect_rc 3 kill; expect_out "SIGKILL"; gone kill
echo "ok   validate: a program ignoring SIGTERM is killed"

# already running: a process with the game's name that this script did not start
cp tools/fixtures/fake-transport-fever.sh "$T/FakeTransportFever3"
FAKE_MODE=hang "$T/FakeTransportFever3" --validate x "$T/x.json" & other=$!
sleep 0.5
run
expect_rc 2 running; expect_out "already running"
kill -0 "$other" 2>/dev/null || fail "running: the other process was stopped"
kill "$other"; wait "$other" 2>/dev/null
echo "ok   validate: refuses to start while the game is running, and leaves that process alone"

# Ctrl+C (the script traps INT and TERM alike; a background job in a script ignores INT, so send TERM): stops the game program it started stops the game program it started
FAKE_MODE=hang scripts/validate.sh >"$T/int.out" 2>&1 & v=$!
sleep 3
kill -TERM "$v"; wait "$v" 2>/dev/null; rc=$?
[ "$rc" -eq 130 ] || { out=$(cat "$T/int.out"); fail "interrupt: expected exit 130, got $rc"; }
sleep 0.5; gone interrupt
echo "ok   validate: an interrupt stops the game program it started"

# only the newest TF3_VALIDATE_KEEP copies are kept
rm -rf "$T/backups"; mkdir "$T/backups"
for n in 1 2 3 4 5; do echo old > "$T/backups/stdout-2020010$n-000000.txt"; done
echo keep-me > "$T/backups/notes.txt"
FAKE_MODE=pass TF3_VALIDATE_KEEP=3 run
[ "$(ls "$T/backups" | grep -c '^stdout-')" -eq 3 ] || fail "prune: expected 3 copies"
[ -f "$T/backups/notes.txt" ] || fail "prune: removed a file it did not make"
echo "ok   validate: keeps only the newest copies it made"
