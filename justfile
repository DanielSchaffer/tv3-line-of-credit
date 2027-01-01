# Staging-area links for Transport Fever 3 (see README). Run `just` to list recipes.
# Set TF3_STAGING_AREA to override the staging-area folder.

default:
    @just --list

# Point a mod's staging link at a branch (creates a worktree in .worktrees/ if needed)
link branch mod="urban-development":
    @scripts/staging.sh link {{quote(mod)}} {{quote(branch)}}

# Show each staging link: branch, commit, dirty or missing
status:
    @scripts/staging.sh status

# List branches that can be linked
branches:
    @scripts/staging.sh branches

# Remove a mod's staging link
unlink mod="urban-development":
    @scripts/staging.sh unlink {{quote(mod)}}

# Install the pinned dev tools (Lua 5.2, just) and the Teal compiler; idempotent
setup:
    @tools/setup.sh

# Type check and tests (never starts the game)
check:
    @tools/check.sh

# Our mods' errors and warnings, caught ones too, with stack traces, from the game's latest log (crash_dump/stdout.txt), or the given file
log file="":
    @scripts/staging.sh log {{quote(file)}}

# Snapshot the game's readable files into ~/Workspace/tv3-game-files, commit and tag build-<buildid>
snapshot-game:
    @python3 -I scripts/snapshot_game.py --commit

# Run the game's own mod validator on a staged mod (starts the game program briefly; refuses if the game is running)
validate mod="urban-development":
    @scripts/validate.sh {{quote(mod)}}
