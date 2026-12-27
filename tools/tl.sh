#!/usr/bin/env bash
# Runs the project-local tl (see tools/setup-tl.sh) from the repository root, so tlconfig.lua is found.
set -euo pipefail
cd "$(dirname "$0")/.."
V="${LUA_VERSION:-5.4}"
[ -x .luarocks/bin/tl ] || { echo "tl is not installed: run tools/setup-tl.sh" >&2; exit 2; }
export LUA_PATH="$PWD/.luarocks/share/lua/$V/?.lua;$PWD/.luarocks/share/lua/$V/?/init.lua;;"
export LUA_CPATH="$PWD/.luarocks/lib/lua/$V/?.so;;"
exec .luarocks/bin/tl "$@"
