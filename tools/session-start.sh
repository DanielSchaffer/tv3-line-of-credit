#!/usr/bin/env bash
# Claude Code SessionStart hook: runs tools/setup.sh. Prints one line on success; on failure prints the cause
# to stdout, which the agent sees (a non-zero exit would show only the user).
cd "$(dirname "$0")/.."
if out=$(tools/setup.sh 2>&1); then
    echo "$out" | tail -1
else
    echo "SETUP FAILED: the dev tools (Lua 5.2, tl) are not installed. Do not install another runtime; report this to the user."
    echo "$out" | tail -15
fi
