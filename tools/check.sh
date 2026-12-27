#!/usr/bin/env bash
# Type check + tests, for `just check`. Never starts the game.
# Usage: tools/check.sh [lua-interpreter]   (default lua5.2, the version the game embeds)
set -uo pipefail
cd "$(dirname "$0")/.."
LUA="${1:-lua5.2}"

[ -x .luarocks/bin/tl ] || {
    echo "check: the Teal compiler (tl) is not installed. Run: tools/setup-tl.sh" >&2
    echo "       (needs luarocks and Lua 5.1-5.4; if luarocks can't find one: LUA_DIR=/opt/homebrew/opt/lua@5.4 tools/setup-tl.sh)" >&2
    exit 2
}
command -v "$LUA" >/dev/null 2>&1 || {
    echo "check: Lua interpreter '$LUA' not found. The tests must run on Lua 5.2, the version the game embeds." >&2
    echo "       Install Lua 5.2, or name another interpreter for a rougher local run: just check lua5.4" >&2
    exit 2
}

failed=0
echo "== type check =="
tools/typecheck.sh || failed=1
echo "== tests ($LUA) =="
tools/test.sh "$LUA" || failed=1
if [ "$failed" -eq 0 ]; then echo "check passed"; else echo "check FAILED" >&2; fi
exit "$failed"
