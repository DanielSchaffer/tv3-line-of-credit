#!/usr/bin/env bash
# Runs the pinned Teal compiler (see tools/setup.sh) from the repository root, so tlconfig.lua is found.
set -euo pipefail
cd "$(dirname "$0")/.."
. tools/env.sh
require_tools
exec "$TL_TREE/bin/tl" "$@"
