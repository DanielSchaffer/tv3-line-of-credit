#!/usr/bin/env bash
# Sets up the dev tools (`just setup` runs this; use it directly before just is installed). Idempotent.
# Installs the tools pinned in mise.toml (Lua 5.2, just), then the pinned Teal compiler (tl) into a cache
# shared by all worktrees. Needs mise (https://mise.jdx.dev). Safe to run in several worktrees at once.
set -euo pipefail
cd "$(dirname "$0")/.."
. tools/env.sh
[ -x "$MISE" ] || { echo "setup: mise is not installed (https://mise.jdx.dev)" >&2; exit 1; }

# One setup at a time per machine; later runs find everything installed and return quickly.
mkdir -p "$TV3_CACHE"
until mkdir "$TV3_CACHE/setup.lock" 2>/dev/null; do sleep 1; done
trap 'rmdir "$TV3_CACHE/setup.lock"' EXIT

"$MISE" trust --quiet mise.toml
"$MISE" install --quiet
if [ ! -f "$TL_TREE/.complete" ]; then
    echo "setup: installing tl $TL_VERSION"
    rm -rf "$TL_TREE"
    "$MISE" exec -- luarocks --tree "$TL_TREE" install tl "$TL_VERSION" >/dev/null
    touch "$TL_TREE/.complete"
fi
echo "setup: ready ($("$MISE" which lua) , tl $TL_VERSION)"
