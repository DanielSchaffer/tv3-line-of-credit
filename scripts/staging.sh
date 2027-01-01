#!/usr/bin/env bash
# Manage Transport Fever 3 staging-area symlinks that point at mod folders in
# this repo's checkouts. See README ("Switching the staging link between branches").
#
# Usage: staging.sh link <mod> <branch> | status | branches | unlink <mod> | log [file] | resolve <mod> | staging-area
# (resolve prints "<package> <modId>"; staging-area prints the folder; both are used by validate.sh)
# <mod> is a package under mods/ (e.g. urban-development) or a modId.
# Env: TF3_STAGING_AREA overrides the staging-area folder; TF3_LOG overrides the log file `log` reads.
set -euo pipefail

die() { echo "error: $*" >&2; exit 1; }

# The first entry of `git worktree list` is always the main checkout.
MAIN_ROOT=$(git worktree list --porcelain | sed -n '1s/^worktree //p')
[ -n "$MAIN_ROOT" ] || die "not inside a git repository"
WORKTREES_DIR="$MAIN_ROOT/.worktrees"

staging_area() {
    if [ -n "${TF3_STAGING_AREA:-}" ]; then
        [ -d "$TF3_STAGING_AREA" ] || die "TF3_STAGING_AREA is not a directory: $TF3_STAGING_AREA"
        printf '%s\n' "$TF3_STAGING_AREA"
        return
    fi
    local matches=() d
    for d in "$HOME"/Library/Application\ Support/Steam/userdata/*/3493540/local/staging_area \
             "$HOME"/.local/share/Steam/userdata/*/3493540/local/staging_area; do
        [ -d "$d" ] && matches+=("$d")
    done
    if [ "${#matches[@]}" -eq 0 ]; then
        die "no staging area found; set TF3_STAGING_AREA to its path"
    elif [ "${#matches[@]}" -gt 1 ]; then
        printf 'error: several staging areas found; set TF3_STAGING_AREA to one of:\n' >&2
        printf '  %s\n' "${matches[@]}" >&2
        exit 1
    fi
    printf '%s\n' "${matches[0]}"
}

# Prints "<package>\t<modId>" for every mod in this checkout's mods/ folder: the
# one directory in each package that is not "tests" or "tealdef".
list_mods() {
    local d
    for d in "$(git rev-parse --show-toplevel)"/mods/*/*/; do
        [ -d "$d" ] || continue
        d=${d%/}
        case "$(basename "$d")" in tests|tealdef) continue ;; esac
        printf '%s\t%s\n' "$(basename "$(dirname "$d")")" "$(basename "$d")"
    done
}

# Resolves a package name or modId to "<package> <modId>".
resolve_mod() {
    local want=$1 pkg id
    while IFS=$'\t' read -r pkg id; do
        if [ "$want" = "$pkg" ] || [ "$want" = "$id" ]; then
            printf '%s %s\n' "$pkg" "$id"
            return
        fi
    done < <(list_mods)
    die "unknown mod '$want'; available: $(list_mods | cut -f1 | paste -sd' ' -)"
}

# Prints the path of the worktree with branch $1 checked out, if any.
worktree_for_branch() {
    git worktree list --porcelain | awk -v ref="refs/heads/$1" '
        /^worktree / { path = substr($0, 10) }
        $0 == "branch " ref { print path; exit }'
}

cmd_link() {
    local mod=${1:-urban-development} branch=${2:-}
    [ -n "$branch" ] || die "usage: link <mod> <branch>"
    local pkg id staging link wt
    read -r pkg id < <(resolve_mod "$mod")
    staging=$(staging_area)
    link="$staging/$id"
    if [ -e "$link" ] && [ ! -L "$link" ]; then
        die "$link exists and is not a symlink; move it away yourself, nothing was changed"
    fi

    [ "$(git check-ref-format --branch "$branch" 2>/dev/null)" = "$branch" ] \
        || die "'$branch' is not a valid branch name"

    wt=$(worktree_for_branch "$branch")
    if [ -z "$wt" ]; then
        local slug=${branch//\//-}
        wt="$WORKTREES_DIR/$slug"
        [ ! -e "$wt" ] || die "$wt already exists but does not have '$branch' checked out"
        if git show-ref --verify --quiet "refs/heads/$branch"; then
            git worktree add "$wt" "$branch" >&2
        elif git show-ref --verify --quiet "refs/remotes/origin/$branch"; then
            git worktree add --track -b "$branch" "$wt" "origin/$branch" >&2
        else
            die "no branch '$branch' (local or origin); see: branches"
        fi
    fi

    local target="$wt/mods/$pkg/$id"
    [ -d "$target" ] || die "branch '$branch' has no $target (mod not on that branch)"
    # Remove the old symlink first so ln can never create the new one inside the old target.
    if [ -L "$link" ]; then rm "$link"; fi
    # A link under the old author prefix would load the mod a second time.
    local legacy="$staging/danielschaffer_${id#trexarming_}"
    [ "$id" != trexarming_urban_development ] || legacy="$staging/danielschaffer_town_rci"
    if [ -L "$legacy" ]; then rm "$legacy"; echo "removed old link $legacy"; fi
    ln -s "$target" "$link"
    echo "$id -> $target ($branch)"
}

cmd_status() {
    local staging pkg id link target
    staging=$(staging_area)
    echo "staging area: $staging"
    local found=0
    for link in "$staging"/*; do
        [ -L "$link" ] || continue
        found=1
        id=$(basename "$link")
        target=$(readlink "$link")
        case "$id" in
            danielschaffer_town_rci) printf '%s\n  old name: "just link" replaces it with trexarming_urban_development\n' "$id" ;;
            danielschaffer_line_of_credit) printf '%s\n  old name: "just link" replaces it with trexarming_line_of_credit\n' "$id" ;;
        esac
        if [ ! -e "$target" ]; then
            printf '%s\n  -> %s\n  MISSING (target no longer exists)\n' "$id" "$target"
            continue
        fi
        local top branch commit dirty
        top=$(git -C "$target" rev-parse --show-toplevel 2>/dev/null || true)
        if [ -z "$top" ]; then
            printf '%s\n  -> %s\n  not in a git checkout\n' "$id" "$target"
            continue
        fi
        branch=$(git -C "$top" symbolic-ref --short -q HEAD || echo "(detached)")
        commit=$(git -C "$top" rev-parse --short HEAD)
        if [ -n "$(git -C "$top" status --porcelain)" ]; then dirty="uncommitted changes"; else dirty="clean"; fi
        printf '%s\n  -> %s\n  branch %s, commit %s, %s\n' "$id" "$target" "$branch" "$commit" "$dirty"
    done
    [ "$found" -eq 1 ] || echo "no symlinks"
}

cmd_branches() {
    local b wt
    echo "local branches (worktree, if checked out):"
    while read -r b; do
        wt=$(worktree_for_branch "$b")
        printf '  %s%s\n' "$b" "${wt:+  [$wt]}"
    done < <(git for-each-ref --format='%(refname:short)' refs/heads)
    echo "remote-only branches (link creates a local tracking branch):"
    while read -r b; do
        b=${b#origin/}
        [ "$b" = HEAD ] || [ "$b" = origin ] && continue
        git show-ref --verify --quiet "refs/heads/$b" || printf '  %s\n' "$b"
    done < <(git for-each-ref --format='%(refname:short)' refs/remotes/origin)
}

cmd_unlink() {
    local mod=${1:-urban-development} pkg id link
    read -r pkg id < <(resolve_mod "$mod")
    link="$(staging_area)/$id"
    if [ -L "$link" ]; then
        rm "$link"
        echo "removed $link"
    elif [ -e "$link" ]; then
        die "$link is not a symlink; refusing to remove it"
    else
        echo "nothing to remove: $link does not exist"
    fi
}

# Prints our mods' problems, with their stack traces, from a game log: the latest (crash_dump/stdout.txt, next to
# staging_area; the game overwrites it on every start), or the file given as the argument or in TF3_LOG.
# An entry starts with "[date - LEVEL - thread - source]" and includes the lines after it that don't. It is shown
# when it names one of our mods and is a WARNING/ERROR/CRITICAL/FATAL, reports an "Exception type" that blames or has a stack frame in our mod (not just the loaded-mods list), or says
# "Most likely caused by this mod". (Lua errors are logged as VERBOSE entries with an "Exception type" line.)
# Errors our scripts catch are printed without that header, as "<TAG> PROBLEM ..." or "<TAG> ERROR ...": each such line
# is an entry of its own, with its stack traceback, and is always shown. Other lines starting with a tag in capitals
# are our status prints and are left out. Entries that differ only in the header or
# the minidump name are shown once, with a count.
cmd_log() {
    local log=${1:-${TF3_LOG:-}}
    if [ -z "$log" ]; then
        local area
        area=$(staging_area) || exit 1
        log="$(dirname "$area")/crash_dump/stdout.txt"
    fi
    [ -f "$log" ] || die "no game log at $log (has the game been started?)"
    echo "log: $log ($(date -r "$(stat -f %m "$log" 2>/dev/null || stat -c %Y "$log")" '+%Y-%m-%d %H:%M:%S'))"
    [ -s "$log" ] || { echo "the log is empty"; return 0; }
    local out rc=0
    out=$(awk '
        function flush(    key) {
            if (caught || (entry ~ /trexarming_|urban_development|line_of_credit|LineOfCredit/ &&
                (bad || entry ~ /Most likely caused by this mod/ ||
                 (entry ~ /Exception type/ && entry ~ /trexarming_[a-z_]+::|triggered by mod: trexarming_|urban_development[.]|line_of_credit[.]|LineOfCredit/)))) {
                sub(/\n+$/, "", entry)
                key = entry
                sub(/^\[[^]]*\]/, "", key)
                sub(/\n[^\n]*Minidump: [^\n]*/, "", key)
                if (!count[key]++) { order[++n] = key; first[key] = entry }
            }
        }
        /^\[[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9:]+Z - / {
            flush(); entry = $0; caught = 0
            bad = ($0 ~ / - (ERROR|WARNING|CRITICAL|FATAL) +- /)
            next
        }
        /^[A-Z][A-Z]+ (PROBLEM|ERROR) / { flush(); entry = $0; caught = 1; bad = 0; next }
        # Anything else unindented ends a caught error.
        caught && !/^([ \t]|stack traceback:|$)/ { flush(); entry = $0; caught = 0; next }
        # Our status prints ("TGROW ...") belong to no entry.
        /^[A-Z][A-Z0-9]+ / { next }
        { entry = entry "\n" $0 }
        END {
            flush()
            for (i = 1; i <= n; i++) {
                if (count[order[i]] > 1) print "== " count[order[i]] " times, first:"
                print first[order[i]]
            }
            if (!n) exit 3
        }' "$log") || rc=$?
    [ "$rc" -eq 0 ] && { printf '%s\n' "$out"; return 1; }
    [ "$rc" -eq 3 ] || die "could not read the log (awk exit $rc)"
    echo "no errors or warnings for trexarming_*, urban_development or line_of_credit"
}

case "${1:-}" in
    resolve)      shift; resolve_mod "${1:-urban-development}" ;;
    staging-area) staging_area ;;
    log)      shift; cmd_log "$@" ;;
    link)     shift; cmd_link "$@" ;;
    status)   cmd_status ;;
    branches) cmd_branches ;;
    unlink)   shift; cmd_unlink "$@" ;;
    *) die "usage: staging.sh link <mod> <branch> | status | branches | unlink <mod> | log [file] | resolve <mod> | staging-area" ;;
esac
