#!/usr/bin/env bash
# Type check + tests, for `just check`. Never starts the game. Uses the pinned Lua 5.2 (tools/setup.sh).
set -uo pipefail
cd "$(dirname "$0")/.."

failed=0
echo "== type check =="
tools/typecheck.sh || failed=1
echo "== type check against the CI stand-ins (TL_STUBS=1) =="
TL_STUBS=1 tools/typecheck.sh || failed=1
echo "== tests =="
tools/test.sh || failed=1
if [ "$failed" -eq 0 ]; then echo "check passed"; else echo "check FAILED" >&2; fi
exit "$failed"
