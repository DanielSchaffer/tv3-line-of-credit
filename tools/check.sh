#!/usr/bin/env bash
# Type check + tests, for `just check`. Never starts the game.
# Usage: tools/check.sh [lua-interpreter]   (default: lua5.2, else lua5.4 or 5.3)
set -uo pipefail
cd "$(dirname "$0")/.."
if [ -n "${1:-}" ]; then
    LUA="$1"
else
    # Prefer Lua 5.2 (the game's version, and CI's); fall back to another version the specs support.
    LUA=""
    for c in lua5.2 lua5.4 lua5.3 /opt/homebrew/opt/lua@5.4/bin/lua5.4 /opt/homebrew/opt/lua@5.3/bin/lua5.3; do
        command -v "$c" >/dev/null 2>&1 && { LUA="$c"; break; }
    done
fi

[ -x .luarocks/bin/tl ] || {
    echo "check: the Teal compiler (tl) is not installed. Run: tools/setup-tl.sh" >&2
    echo "       (needs luarocks and Lua 5.1-5.4; if luarocks can't find one: LUA_DIR=/opt/homebrew/opt/lua@5.4 tools/setup-tl.sh)" >&2
    exit 2
}
if [ -z "$LUA" ] || ! command -v "$LUA" >/dev/null 2>&1; then
    echo "check: no usable Lua found (tried lua5.2, lua5.4, lua5.3${1:+, and '$1'}). Install Lua 5.2 (the game's version) or 5.4." >&2
    exit 2
fi
ver=$("$LUA" -v 2>&1 | head -1 | cut -d" " -f1,2)
case "$ver" in
    "Lua 5.2"*) echo "check: running the specs on $ver" ;;
    *) echo "check: running the specs on $ver; the game embeds Lua 5.2 and CI runs the specs on 5.2" ;;
esac

failed=0
echo "== type check =="
tools/typecheck.sh || failed=1
echo "== type check against the CI stand-ins (TL_STUBS=1) =="
TL_STUBS=1 tools/typecheck.sh || failed=1
echo "== tests ($LUA) =="
tools/test.sh "$LUA" || failed=1
if [ "$failed" -eq 0 ]; then echo "check passed"; else echo "check FAILED" >&2; fi
exit "$failed"
