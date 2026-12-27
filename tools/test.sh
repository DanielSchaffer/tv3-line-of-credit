#!/usr/bin/env bash
# Builds the Lua from the .tl files, then runs both mods' specs. Usage: tools/test.sh [lua5.2|lua5.1|luajit]
set -euo pipefail
cd "$(dirname "$0")/.."
LUA="${1:-lua5.2}"
tools/build-lua.sh
"$LUA" mods/line-of-credit/tests/run.lua
"$LUA" mods/town-rci/tests/run.lua
