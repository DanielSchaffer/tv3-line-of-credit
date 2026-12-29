#!/usr/bin/env bash
# Checks scripts/validate.sh against a fake game program (tools/fixtures/fake-transport-fever.sh). Never starts the game.
set -uo pipefail
cd "$(dirname "$0")/.."
ROOT=$PWD
T=$(mktemp -d "${TMPDIR:-/tmp}/tf3-validate-test.XXXXXX")
export TMPDIR=$T    # validate.sh's work folders, including the ones it keeps, go away with this run's folder
# A name no other run, worker or game shares: the already-running check then sees only this test's own fakes.
NAME="FakeTF3-$(basename "$T" | sed 's/.*[.]//')"
cleanup() {
    trap '' INT TERM HUP
    local p
    for p in $(jobs -p); do kill "$p" 2>/dev/null; done
    # only processes whose command line holds the unique name above: this run's own fakes
    pkill -f "/$NAME" 2>/dev/null; pkill -f "$NAME --validate" 2>/dev/null; pkill -f "echo $NAME" 2>/dev/null
    sleep 0.3; pkill -KILL -f "/$NAME" 2>/dev/null
    rm -rf "$T"
}
trap cleanup EXIT
trap 'exit 130' INT TERM HUP
GAME="$T/Game Dir/Transport Fever 3"       # spaces on purpose
AREA="$T/user data/local/staging_area"
mkdir -p "$GAME" "$AREA" "$T/user data/local/crash_dump"
cp tools/fixtures/fake-transport-fever.sh "$GAME/$NAME"
ln -s "$ROOT/mods/urban-development/trexarming_urban_development" "$AREA/trexarming_urban_development"
LOG="$T/user data/local/crash_dump/stdout.txt"
export TF3_BIN_NAME=$NAME TF3_DIR="$GAME" TF3_STAGING_AREA="$AREA" TF3_VALIDATE_BACKUP_DIR="$T/backups"
export TF3_VALIDATE_POLL=0.1 TF3_VALIDATE_TIMEOUT=20 TF3_VALIDATE_GRACE=2 FAKE_LOG="$LOG" FAKE_ARGS="$T/args"

fail() { echo "FAIL validate: $1"; [ -z "${out:-}" ] || printf '%s\n' "$out" | sed 's/^/  | /'; exit 1; }
run() { rc=0; out=$(scripts/validate.sh "$@" 2>&1) || rc=$?; }
expect_rc() { [ "$rc" -eq "$1" ] || fail "$2: expected exit $1, got $rc"; }
expect_out() { printf '%s\n' "$out" | grep -qF -- "$1" || fail "output lacks: $1"; }
gone() { ! ps -axo args= | grep -F "$GAME/$NAME" | grep -vq grep || fail "$1: the fake game program is still running"; }

echo "previous game run" > "$LOG"
FAKE_MODE=pass run
expect_rc 0 pass; expect_out "VALIDATION PASSED"; expect_out "copied the current game log"
expect_out "Do not click anything"
grep -qx "StagingArea,trexarming_urban_development" "$T/args" || fail "pass: wrong --validate argument"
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

FAKE_MODE=mixed run
expect_rc 1 mixed; expect_out "VALIDATION FAILED"
FAKE_MODE=log-mixed run
expect_rc 1 log-mixed; expect_out "VALIDATION FAILED"
echo "ok   validate: a failure wins over a pass, in the report's company and in the log alone"

FAKE_MODE=odd-json TF3_VALIDATE_TIMEOUT=2 run
expect_rc 3 odd-json; expect_out "TIMEOUT"; gone odd-json
echo "ok   validate: a report with unrecognised values is not a pass"

FAKE_MODE=quick run
expect_rc 0 quick; expect_out "VALIDATION PASSED"; expect_out "report:"
FAKE_MODE=quick-log-only run
expect_rc 0 quick-log-only; expect_out "VALIDATION PASSED"; expect_out "result read from the log"
FAKE_MODE=quick-nothing TF3_VALIDATE_EXIT_WAIT=1 run
expect_rc 3 quick-nothing; expect_out "exited and left no result"; expect_out "why there is no result"; expect_out "kept for inspection"
echo "ok   validate: a program that writes its result and exits at once passes; one that exits with nothing fails"

FAKE_MODE=real FAKE_REPORT=full run
expect_rc 0 real; expect_out "VALIDATION PASSED"; expect_out "report:"
FAKE_MODE=real FAKE_REPORT=none run
expect_rc 0 real-log; expect_out "result read from the log"
FAKE_MODE=real FAKE_REPORT=nocrit run
expect_rc 0 real-nocrit; expect_out "result read from the log"
FAKE_MODE=handover FAKE_REPORT=full TF3_VALIDATE_EXIT_WAIT=1 run
expect_rc 0 handover; expect_out "VALIDATION PASSED"
# the handed-over process ends by itself; the script must not stop it
for _ in $(seq 60); do ps -axo args= | grep -F "$GAME/$NAME" | grep -vq grep || break; sleep 0.2; done
echo "ok   validate: the real log format and timing (result at 2 s, exit at 6 s), reports with or without the flags, and a launcher that hands over"

FAKE_MODE=hang TF3_VALIDATE_TIMEOUT=2 run
expect_rc 3 hang; expect_out "TIMEOUT"; gone hang
echo "ok   validate: no result times out with exit 3 and the game program is stopped"

FAKE_MODE=hang FAKE_IGNORE_TERM=1 TF3_VALIDATE_TIMEOUT=1 run
expect_rc 3 kill; expect_out "SIGKILL"; gone kill
echo "ok   validate: a program ignoring SIGTERM is killed"

# already running: a process with the game's name that this script did not start
cp tools/fixtures/fake-transport-fever.sh "$T/$NAME"
# (a script would show its interpreter in ps, as "bash <path>"; exec -a makes ps show what a native program shows)
( FAKE_MODE=hang exec -a "$T/$NAME" bash "$T/$NAME" --validate x "$T/x.json" ) & other=$!
sleep 0.5
run
expect_rc 2 running; expect_out "already running"
kill -0 "$other" 2>/dev/null || fail "running: the other process was stopped"
kill "$other"; wait "$other" 2>/dev/null
echo "ok   validate: refuses to start while the game is running, and leaves that process alone"

# the game as Steam shows it ("./name", started from its folder) and mentions of the name that are not the game
( cd "$GAME" && FAKE_MODE=hang exec -a ./$NAME bash ./$NAME --validate x "$T/x.json" ) & other=$!
sleep 0.5
run
expect_rc 2 relative; expect_out "already running"
kill "$other"; wait "$other" 2>/dev/null
mkdir -p "$T/with space"; cp tools/fixtures/fake-transport-fever.sh "$T/with space/$NAME"
( FAKE_MODE=hang exec -a "$T/with space/$NAME" bash "$T/with space/$NAME" --validate x "$T/x.json" ) & other=$!
sleep 0.5
run
expect_rc 2 spaces; expect_out "already running"
kill "$other"; wait "$other" 2>/dev/null
tail -f "$GAME/$NAME" >/dev/null 2>&1 & other=$!   # an editor-like command that only mentions the path
sh -c "sleep 30; echo $NAME" & other2=$!  # a shell that only mentions the name
sleep 0.5
FAKE_MODE=pass run
expect_rc 0 mentions; expect_out "VALIDATION PASSED"
kill "$other" "$other2" 2>/dev/null; wait "$other" "$other2" 2>/dev/null
echo "ok   validate: detects ./name and paths with spaces, ignores commands that merely mention the name"

# runs in the same second keep every copy (a stand-in `date` makes the time stamp the same)
rm -rf "$T/backups" "$T/bin"; mkdir "$T/backups" "$T/bin"
printf '#!/bin/sh\necho 20260101-000000\n' > "$T/bin/date"; chmod +x "$T/bin/date"
echo "run 1" > "$LOG"
for n in 1 2 3; do PATH="$T/bin:$PATH" FAKE_MODE=pass TF3_VALIDATE_KEEP=9 run; done
[ "$(ls "$T/backups" | grep -c '^stdout-')" -eq 3 ] || fail "backups: expected 3 copies, got: $(ls "$T/backups")"
grep -lx "run 1" "$T"/backups/stdout-*.txt >/dev/null || fail "backups: the first copy was overwritten"
PATH="$T/bin:$PATH" FAKE_MODE=pass TF3_VALIDATE_KEEP=2 run
[ "$(ls "$T/backups" | grep -c '^stdout-')" -eq 2 ] || fail "backups: pruning with suffixed names failed"
grep -lx "run 1" "$T"/backups/stdout-*.txt >/dev/null && fail "backups: the oldest copy should have been pruned"
echo "ok   validate: log copies are never overwritten, and pruning keeps the newest"

# Ctrl+C (the script traps INT and TERM alike; a background job in a script ignores INT, so send TERM):: stops the game program it started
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
