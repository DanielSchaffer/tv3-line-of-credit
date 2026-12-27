# Game mod validator (`--validate`)

The game binary has a command-line validator. **Run on this Mac, 2026-12-27, once, on `danielschaffer_town_rci` only.** Everything else below is read from the binary's strings and is untested.

## Command

```
cd "<Steam>/steamapps/common/Transport Fever 3"
./TransportFever3 --validate StagingArea,<modId> <output.json>
```

The binary's own usage text also lists `--validate <source,modHubId>|<modId> [json-outputpath] [--and-cook cook-output-path]` and `--validate-all mod.io json-prefix`. `--and-cook` and `--validate-all` were not run.

## What happened on this Mac

- It started the game program (not through Steam), logged "Validating Modhub mod StagingArea,danielschaffer_town_rci … this can take up to a minute", then "Validation Passed without issues." about 14 s after launch, wrote the JSON and logged "Normal shutdown. Bye!".
- The staging entry was a symlink into a worktree; the validator validated it, so it follows the symlink.
- The JSON had `levelPc` and `levelConsole` `"Info"`, `criticalPc` and `criticalConsole` `false`, and `messages: null`.
- The process did not exit by itself. A dialog "User Profile Creation Failed. Could not initialize user profile backend." appeared and blocked until the process was stopped (SIGTERM after 90 s). Whether this is caused by starting the binary outside Steam is a guess. The exit code of an uninterrupted run is therefore unknown.
- The run overwrote `crash_dump/stdout.txt` (the game writes a fresh log on every start) and rewrote `settings.lua` and `settings_keys_v3.lua`; the game does this on any start.
- Not tested: whether a broken `.tl` file fails validation, and any mod other than Town RCI.

`just validate [mod]` ([`scripts/validate.sh`](../../scripts/validate.sh)) wraps this command: it waits for the JSON report (or the log's "Validation Passed" line), then stops the game program with SIGTERM, because of the dialog. Two real runs: the first (above) needed SIGTERM and showed the dialog; in the second (2026-12-27 11:33) the program exited by itself about 3 s after the start, with no dialog seen, logging "Validation Passed without issues.", "Writing validation result to file: …" and "Normal shutdown. Bye!". Both real runs printed NO RESULT although the log had the result. Not reproduced with the real log's format and timing through the fake program, which passes; the most likely cause is that the process the script starts exits early (a launcher) while the game goes on, so the script now keeps waiting (`TF3_VALIDATE_EXIT_WAIT`, default 15 s, and while any game program runs). With no result it prints why each source was rejected and keeps the temporary folder with the report. Otherwise the script's own tests use a fake program. Still to confirm in a real run: the report's `messages` format for warnings and errors, the log line of a failed validation (the script looks for "Validation Failed"), and that SIGTERM stops the program when the script starts it.

## Read from files

- By its messages the validator checks required files, extensions, path case and length, mod size, JSON and Lua parsing, privileged and deprecated APIs, dependencies and resource loading.
- `base/mod_validator_apis.lua` in `base/content/base.zip` lists the privileged and deprecated APIs it looks for.
- A Mod Hub upload runs the validation in game and cancels on errors.
- The wiki's [Mod validator tool](https://wiki.transportfever3.com/doku.php?id=modding:tools:modvalidator) is a Windows program for Transport Fever 2, not adapted for TF3.
