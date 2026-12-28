#!/usr/bin/env bash
# Builds the Lua from the .tl files, then runs both mods' specs. Usage: tools/test.sh [lua-interpreter] (default lua5.2, the version the game embeds)
set -euo pipefail
cd "$(dirname "$0")/.."
LUA="${1:-lua5.2}"
tools/build-lua.sh
"$LUA" mods/line-of-credit/tests/run.lua
"$LUA" mods/town-rci/tests/run.lua
"$LUA" mods/depot-test/tests/run.lua
tools/test_log.sh
tools/test_validate.sh
