#!/usr/bin/env bash
# Stand-in for the game program, used by tools/test_validate.sh. It never starts the real game.
# FAKE_MODE: pass | warn | fail | mixed (report passes, log says both) | log-mixed (no report; log says both) | quick (writes the result and exits at once, like the real game's second run) | hang (no result) | slow-json (a half-written report first)
# FAKE_LOG: the log file to write (the real game writes crash_dump/stdout.txt). FAKE_ARGS: file that receives the arguments.
set -u
[ -z "${FAKE_ARGS:-}" ] || printf '%s\n' "$@" > "$FAKE_ARGS"
[ "${1:-}" = "--validate" ] || exit 64
json=$3
[ -z "${FAKE_LOG:-}" ] || echo "[2026-12-27 10:00:00Z - INFO - main - fake] Starting" > "$FAKE_LOG"
case "${FAKE_MODE:-pass}" in
    pass)
        echo "Validation Passed without issues." >> "$FAKE_LOG"
        echo '{"levelPc":"Info","levelConsole":"Info","criticalPc":false,"criticalConsole":false,"messages":null}' > "$json" ;;
    warn)
        echo "Validation Passed with warnings." >> "$FAKE_LOG"
        echo '{"levelPc":"Warning","levelConsole":"Warning","criticalPc":false,"criticalConsole":false,"messages":["fake warning"]}' > "$json" ;;
    fail)
        echo "Validation Failed." >> "$FAKE_LOG"
        echo '{"levelPc":"Error","levelConsole":"Error","criticalPc":true,"criticalConsole":true,"messages":["fake error"]}' > "$json" ;;
    mixed)
        printf '%s\n' "Validation Passed without issues." "Validation Failed." >> "$FAKE_LOG"
        echo '{"levelPc":"Info","levelConsole":"Info","criticalPc":false,"criticalConsole":false,"messages":null}' > "$json" ;;
    log-mixed)
        printf '%s\n' "Validation Passed without issues." "Validation Failed." >> "$FAKE_LOG" ;;
    odd-json)
        echo "Validation Passed without issues." >> "$FAKE_LOG"
        echo '{"criticalPc":"maybe","criticalConsole":null}' > "$json" ;;
    quick)
        printf '%s\n' "Validation Passed without issues." "Writing validation result to file: $json" "Normal shutdown. Bye!" >> "$FAKE_LOG"
        echo '{"levelPc":"Info","levelConsole":"Info","criticalPc":false,"criticalConsole":false,"messages":null}' > "$json"
        exit 0 ;;
    quick-log-only)
        printf '%s\n' "Validation Passed without issues." "Writing validation result to file: $json" "Normal shutdown. Bye!" >> "$FAKE_LOG"
        exit 0 ;;
    quick-nothing) exit 0 ;;
    slow-json)
        printf '{"levelPc":"Info","levelConsole":"Info","criticalPc":true,' > "$json"
        sleep 2
        echo '"criticalConsole":true,"messages":["late"]}' >> "$json" ;;
    hang) ;;
esac
# like the game: stays open until stopped
trap 'exit 0' TERM
[ "${FAKE_IGNORE_TERM:-}" = 1 ] && trap '' TERM
while :; do sleep 0.2; done
