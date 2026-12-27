#!/usr/bin/env bash
# Installs the pinned Teal compiler (tl) into ./.luarocks (project-local, gitignored).
# Needs luarocks and a Lua 5.1-5.4 interpreter (tl does not run on Lua 5.5).
# If luarocks cannot find the interpreter, point it at one: LUA_DIR=/opt/homebrew/opt/lua@5.4 tools/setup-tl.sh
set -euo pipefail
cd "$(dirname "$0")/.."
TL_VERSION=0.24.1   # same release the game bundles (base/tl.lua is 0.24.1+dev)
LUA_VERSION="${LUA_VERSION:-5.4}"
args=(--lua-version "$LUA_VERSION" --tree .luarocks)
[ -n "${LUA_DIR:-}" ] && args+=(--lua-dir "$LUA_DIR")
luarocks "${args[@]}" install tl "$TL_VERSION"
