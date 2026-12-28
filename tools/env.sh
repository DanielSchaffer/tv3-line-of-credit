# Sourced by the tools/ scripts. Sets MISE, TL_VERSION and TL_TREE (the tl install shared by all worktrees).
# `require_tools` sets LUA (the pinned Lua 5.2) or exits with a "run just setup" message.
TL_VERSION=0.24.1   # same release the game bundles (base/tl.lua is 0.24.1+dev)
TV3_CACHE="${TV3_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/tv3-mods}"
TL_TREE="$TV3_CACHE/tl-$TL_VERSION-lua5.2"
MISE="$(command -v mise || echo "$HOME/.local/bin/mise")"

require_tools() {
    LUA="$("$MISE" which lua 2>/dev/null)" && [ -f "$TL_TREE/.complete" ] || {
        echo "The pinned Lua 5.2 or the Teal compiler is missing: run 'just setup' (or tools/setup.sh)." >&2
        exit 2
    }
}
