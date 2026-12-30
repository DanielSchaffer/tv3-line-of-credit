# Reputation Test (throwaway)

Test-only mod `trexarming_reputation_test`. Never merged to main. It checks whether a mod can wrap the base towns script, so that reputation works in towns whose development is off. It never sends a development command, so towns stay as they are. Not run in game yet.

- `hook.script.tl` registers a `loadGameScript` modifier that points the base `town.gs` at the wrapper, and logs every game script the hook is called for.
- `towns_wrapper.script.tl` calls the base script unchanged. For towns with development off it then does what the base skips: penalties, recovery, severed connections, marketing, the authority score and the rating graph. Towns with development on are left to the base.
- `commands.script.tl` holds two console commands. They do not need the hook, and nothing runs by itself.

Left out for towns with development off: updates to the delivery rating, and the notification that a marketing campaign has ended.

## Console commands

A 30-point penalty (or `amount`, 0 to 1):

```lua
api.cmd.sendCommand(api.cmd.makeScriptingSendEventCmd("", "ReputationTest", "ReputationTest_Penalty", { town = "Helston" }))
```

**Unsupported:** write score 0.5 (or `score`) straight into the towns script's saved state, and read it back on the next update and 30 s later. Run it last, on a copy of a save:

```lua
api.cmd.sendCommand(api.cmd.makeScriptingSendEventCmd("", "ReputationTest", "ReputationTest_NativeWrite", { town = "Bootle" }))
```

## Log lines (`grep REPTEST crash_dump/stdout.txt`)

| Line | Meaning |
|------|---------|
| `HOOK registered` | The mod's `runFn` ran |
| `HOOK called for <script>: REDIRECTED` / `: left alone` | The game uses the hook for game scripts |
| `WRAPPER running … N towns with development OFF: …` | The wrapper runs as the towns script. Lists scores. One line per copy of the script |
| `CHANGE <town>: score a -> b, authority c -> d, reason=…` | A reputation or authority change in a town with development off |
| `PENALTY of 0.30 sent to …` | The command ran |
| `NATIVE before`, `write returned`, `read 1 of 2`, `read 2 of 2` | The unsupported write |
| `NO TOWN named …` | Misspelled town |

## Link

Quit the game first. From a checkout of this branch: `just link reputation-test reputation-test`; remove with `just unlink reputation-test`. Run it beside Urban Development.
