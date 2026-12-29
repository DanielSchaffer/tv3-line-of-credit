#!/usr/bin/env bash
# Runs Transport Fever 3's own mod validator (`TransportFever3 --validate StagingArea,<modId> <json>`) on a mod in the
# staging area, then stops the game program it started. See docs/api/mod-validator.md.
#
# Usage: validate.sh [mod]     (a package under mods/ or a modId; default urban-development)
# Exit:  0 passed (also with warnings) | 1 failed | 2 not started (game running, missing game/staging link) | 3 timeout or no result
# Env:   TF3_DIR                    the game's install folder (default: found from the staging area, then Steam's usual folders)
#        TF3_STAGING_AREA           the staging-area folder (see staging.sh)
#        TF3_VALIDATE_TIMEOUT       seconds to wait for a result (default 120)
#        TF3_VALIDATE_GRACE         seconds to wait after SIGTERM before SIGKILL (default 10)
#        TF3_VALIDATE_KEEP          log copies to keep (default 5)
#        TF3_VALIDATE_BACKUP_DIR    where log copies go (default: .validate-logs/ in the main checkout, git-ignored)
#        TF3_BIN_NAME               the game program's file name (default TransportFever3; tests use a fake name)
#        TF3_VALIDATE_POLL          seconds between checks (default 0.5)
#        TF3_VALIDATE_EXIT_WAIT     seconds to keep waiting after the process we started has exited (default 15): the real game may
#                                   hand over to another process (Steam) that logs the result later; also waits while a game program runs
# With no result, the report and the temporary folder are kept, and why each source was rejected is printed.
# Never passes --and-cook. Never stops a process it did not start.
set -uo pipefail

die() { echo "error: $*" >&2; exit 2; }

HERE=$(cd "$(dirname "$0")" && pwd)
MOD=${1:-urban-development}
TIMEOUT=${TF3_VALIDATE_TIMEOUT:-120}
GRACE=${TF3_VALIDATE_GRACE:-10}
KEEP=${TF3_VALIDATE_KEEP:-5}
POLL=${TF3_VALIDATE_POLL:-0.5}
BIN_NAME=${TF3_BIN_NAME:-TransportFever3}
EXIT_WAIT=${TF3_VALIDATE_EXIT_WAIT:-15}

read -r PKG MODID < <("$HERE/staging.sh" resolve "$MOD") || exit 2
AREA=$("$HERE/staging.sh" staging-area) || exit 2
[ -e "$AREA/$MODID" ] || die "$AREA/$MODID does not exist; link the mod first (just link <branch>)"

# Game folder: $TF3_DIR, else <Steam>/steamapps/common/Transport Fever 3 next to the staging area's userdata, else the usual places.
find_game_dir() {
    local c steam
    steam=${AREA%/userdata/*}
    for c in "${TF3_DIR:-}" \
             "$steam/steamapps/common/Transport Fever 3" \
             "$HOME/Library/Application Support/Steam/steamapps/common/Transport Fever 3" \
             "$HOME/.local/share/Steam/steamapps/common/Transport Fever 3" \
             "$HOME/.steam/steam/steamapps/common/Transport Fever 3"; do
        [ -n "$c" ] && [ -x "$c/$BIN_NAME" ] && { printf '%s\n' "$c"; return 0; }
    done
    return 1
}
GAME_DIR=$(find_game_dir) || die "game program not found; set TF3_DIR to the game's install folder (the one holding $BIN_NAME)"
BIN="$GAME_DIR/$BIN_NAME"
LOG="$(dirname "$AREA")/crash_dump/stdout.txt"

# Does a command line ("args" from ps) run the game program? Yes when it is the bare name or "./name" (what Steam
# shows), or a path that ends in "/name", is an existing executable file, and is followed by nothing or a space.
# That covers an absolute path with spaces, and rejects "vim /x/name" and "bash -c ./name": their "path" does not exist.
is_game_command() {
    local a=$1 n=$2 rest acc=""
    case "$a" in "$n"|"$n "*|"./$n"|"./$n "*) return 0 ;; esac
    rest=$a
    while [[ "$rest" == *"/$n"* ]]; do
        acc="$acc${rest%%"/$n"*}/$n"
        rest=${rest#*"/$n"}
        case "$rest" in
            ""|" "*) [ -f "$acc" ] && [ -x "$acc" ] && return 0 ;;
        esac
    done
    return 1
}
# Running game programs, as "<pid> <command line>" lines.
running_games() {
    local name line pid args
    name=$(basename "$BIN")
    while IFS= read -r line; do
        line=${line#"${line%%[![:space:]]*}"}
        pid=${line%% *}
        args=${line#* }
        [ "$pid" = "$$" ] && continue
        is_game_command "$args" "$name" && echo "$pid $args"
    done < <(ps -axww -o pid=,args=)
    return 0
}
RUNNING=$(running_games)
if [ -n "$RUNNING" ]; then
    echo "error: Transport Fever 3 is already running; close it first. Nothing was started or stopped." >&2
    printf '  %s\n' "$RUNNING" >&2
    exit 2
fi

# Keep a copy of the log the game is about to overwrite.
BACKUP_DIR=${TF3_VALIDATE_BACKUP_DIR:-$(git -C "$HERE" worktree list --porcelain | sed -n '1s/^worktree //p')/.validate-logs}
if [ -s "$LOG" ]; then
    mkdir -p "$BACKUP_DIR" || die "cannot create $BACKUP_DIR"
    STAMP=$(date +%Y%m%d-%H%M%S)
    COPY="$BACKUP_DIR/stdout-$STAMP.txt"
    n=1
    while [ -e "$COPY" ]; do n=$((n + 1)); COPY="$BACKUP_DIR/stdout-$STAMP-$(printf %02d "$n").txt"; done  # never overwrite a copy
    cp -p -- "$LOG" "$COPY" || die "cannot copy $LOG to $COPY"
    echo "copied the current game log to $COPY"
    # keep only the newest $KEEP copies this script made (names sort by time, then by suffix)
    i=0
    for f in $(ls -1 "$BACKUP_DIR" | grep -E '^stdout-[0-9]{8}-[0-9]{6}(-[0-9]{2})?[.]txt$' | sed 's/[.]txt$//' | sort -r); do
        f="$f.txt"
        i=$((i + 1))
        [ "$i" -gt "$KEEP" ] && rm -f "$BACKUP_DIR/$f"
    done
else
    echo "no game log to copy ($LOG is missing or empty)"
fi

WORK=$(mktemp -d "${TMPDIR:-/tmp}/tf3-validate.XXXXXX") || die "cannot create a temporary folder"
JSON="$WORK/report.json"
MARK="$WORK/started"
PID=""

alive() { [ -n "$PID" ] && kill -0 "$PID" 2>/dev/null && [ "$(ps -o stat= -p "$PID" 2>/dev/null | cut -c1)" != "Z" ]; }

# Stops the process this script started, and only that one: SIGTERM, then SIGKILL if it is still there after $GRACE seconds.
stop_game() {
    alive || return 0
    echo "stopping the game program (pid $PID)"
    kill -TERM "$PID" 2>/dev/null
    local waited=0
    while alive && [ "$waited" -lt "$((GRACE * 10))" ]; do sleep 0.1; waited=$((waited + 1)); done
    if alive; then echo "SIGTERM did not stop it; sending SIGKILL"; kill -KILL "$PID" 2>/dev/null; fi
    wait "$PID" 2>/dev/null
    PID=""
}
KEEP_WORK=0
cleanup() { stop_game; [ "$KEEP_WORK" = 1 ] || rm -rf "$WORK"; }
trap cleanup EXIT
trap 'echo; echo "interrupted"; exit 130' INT TERM HUP

cat <<MSG
Starting Transport Fever 3's own validator for $MODID (--validate only, no cooking).
The game window appears briefly, and sometimes a "User Profile Creation Failed" dialog (seen in one of two runs). Do not click anything:
the game program may exit by itself within seconds; if not, this script stops it once it has a result (the validator takes 2-15 s).
The game also rewrites settings.lua and the log (crash_dump/stdout.txt), as on any start.
MSG

touch "$MARK"
sleep 1  # so the log's modification time, set by the game, is newer than the marker
( cd "$GAME_DIR" && exec "$BIN" --validate "StagingArea,$MODID" "$JSON" </dev/null >/dev/null 2>&1 ) &
PID=$!

# A report counts only when it is complete: ends with "}", has the fields we read, and stopped changing between two checks.
json_complete() {
    [ -s "$JSON" ] || return 1
    [ "$(tr -d ' \t\r\n' < "$JSON" | tail -c 1)" = "}" ] || return 1
    grep -q '"criticalPc"' "$JSON" && grep -q '"criticalConsole"' "$JSON"
}
log_result() {  # prints passed|failed when the log has a result line from this run
    # This run's if the log changed after the marker, or names our report file (the game logs "Writing validation result to file: ...").
    [ "$LOG" -nt "$MARK" ] || grep -qF -- "$JSON" "$LOG" 2>/dev/null || return 1
    if grep -qi 'Validation Failed' "$LOG"; then echo failed      # a failure wins over a pass
    elif grep -qi 'Validation Passed' "$LOG"; then echo passed
    else return 1; fi
}
# Sets RESULT/SOURCE from the report, else from the log. $1 = "final": the program has exited, so the report cannot still
# be growing and the log is complete; take what is there. Otherwise wait for the report to stop changing (or for the log
# line to stand alone for a few seconds).
decide() {
    local final=${1:-} size lr
    if json_complete; then
        size=$(wc -c < "$JSON" | tr -d ' ')
        if [ "$final" = final ] || [ "$size" = "$LAST_SIZE" ]; then
            # failed if either flag is true or the log says so; passed only if both flags are false; else undecided
            lr=$(log_result)
            if grep -Eq '"critical(Pc|Console)"[[:space:]]*:[[:space:]]*true' "$JSON" || [ "$lr" = failed ]; then RESULT=failed
            elif grep -Eq '"criticalPc"[[:space:]]*:[[:space:]]*false' "$JSON" && grep -Eq '"criticalConsole"[[:space:]]*:[[:space:]]*false' "$JSON"; then RESULT=passed; fi
            [ -z "$RESULT" ] || { SOURCE="report"; return 0; }
        fi
        LAST_SIZE=$size
    fi
    if lr=$(log_result); then
        LOG_SEEN=$((LOG_SEEN + 1))
        # the report is written about when the log line appears; give it a few seconds, then trust the log
        if [ "$final" = final ] || [ "$LOG_SEEN" -gt "$(awk -v p="$POLL" 'BEGIN { printf "%d", 5 / p }')" ]; then RESULT=$lr; SOURCE="log"; fi
    fi
}

# Says why each source gave no result.
explain() {
    echo "why there is no result:"
    if [ ! -e "$JSON" ]; then echo "  report: $JSON does not exist"
    elif [ ! -s "$JSON" ]; then echo "  report: $JSON is empty"
    else
        echo "  report: $JSON, $(wc -c < "$JSON" | tr -d ' ') bytes; last character '$(tr -d ' \t\r\n' < "$JSON" | tail -c 1)'; criticalPc: $(grep -c '"criticalPc"' "$JSON"), criticalConsole: $(grep -c '"criticalConsole"' "$JSON") occurrences"
        head -c 600 "$JSON" | sed 's/^/    | /'; echo
    fi
    if [ ! -e "$LOG" ]; then echo "  log: $LOG does not exist"
    else
        echo "  log: $LOG, $(wc -c < "$LOG" | tr -d ' ') bytes, $( [ "$LOG" -nt "$MARK" ] && echo "newer" || echo "NOT newer" ) than the start marker; names our report file: $(grep -cF -- "$JSON" "$LOG" 2>/dev/null)"
        echo "  log lines with 'Validation': $(grep -ci 'Validation' "$LOG" 2>/dev/null) (Failed: $(grep -ci 'Validation Failed' "$LOG" 2>/dev/null), Passed: $(grep -ci 'Validation Passed' "$LOG" 2>/dev/null))"
        grep -i 'Validat\|Normal shutdown' "$LOG" 2>/dev/null | tail -5 | sed 's/^/    | /'
    fi
    echo "  process we started (pid ${PID:-none}) running: $(alive && echo yes || echo no); game programs now: $(running_games | wc -l | tr -d ' ')"
}

RESULT=""; LAST_SIZE=-1; LOG_SEEN=0; SOURCE=""; EXITED=0
waited=0; max=$(awk -v t="$TIMEOUT" -v p="$POLL" 'BEGIN { printf "%d", t / p }')
exit_wait=$(awk -v p="$POLL" -v w="$EXIT_WAIT" 'BEGIN { printf "%d", w / p }')   # the process we started may be a launcher; the game may log later
while [ "$waited" -lt "$max" ]; do
    if alive; then decide; else EXITED=$((EXITED + 1)); decide final; fi
    [ -z "$RESULT" ] || break
    # a game program that is still running (the one we started, or one it handed over to) gets the whole timeout
    if ! alive && [ -n "$(running_games)" ]; then EXITED=0; fi
    if [ "$EXITED" -gt "$exit_wait" ]; then echo "the game program exited and left no result in the report or the log" >&2; break; fi
    sleep "$POLL"; waited=$((waited + 1))
done

stop_game

echo
if [ -z "$RESULT" ]; then
    if [ "$waited" -ge "$max" ]; then echo "TIMEOUT: no validation result within ${TIMEOUT}s" >&2; else echo "NO RESULT" >&2; fi
    echo "log: $LOG" >&2
    explain >&2
    KEEP_WORK=1
    echo "kept for inspection: $WORK (report.json, if the game wrote one)" >&2
    exit 3
fi
if [ "$SOURCE" = "report" ]; then
    echo "report:"
    if command -v jq >/dev/null 2>&1; then jq . "$JSON" 2>/dev/null || cat "$JSON"; else cat "$JSON"; echo; fi
else
    echo "no report file; result read from the log ($LOG):"
    grep -i 'Validation' "$LOG"
fi
echo
if [ "$RESULT" = passed ]; then echo "VALIDATION PASSED for $MODID"; exit 0; fi
echo "VALIDATION FAILED for $MODID" >&2
exit 1
