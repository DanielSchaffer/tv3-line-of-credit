#!/usr/bin/env bash
# Builds the Lua from the .tl files, then runs both mods' specs. Uses the pinned Lua 5.2 (tools/setup.sh), the version the game embeds
set -euo pipefail
cd "$(dirname "$0")/.."
. tools/env.sh
require_tools
tools/build-lua.sh
"$LUA" mods/line-of-credit/tests/run.lua
"$LUA" mods/urban-development/tests/run.lua
"$LUA" mods/depot-test/tests/run.lua
"$LUA" mods/reputation-test/tests/run.lua
tools/test_log.sh
tools/test_validate.sh
