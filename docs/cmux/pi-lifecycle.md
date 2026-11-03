# Pi lifecycle bridge

[cmux integration](README.md) | [AI naming](auto-naming.md) | [Troubleshooting](troubleshooting.md)

## State channel

`just pi` runs [`scripts/cmux/pi-cmux.py`](../../scripts/cmux/pi-cmux.py) on the host through `uv run --script`. When the host has `CMUX_WORKSPACE_ID`, `CMUX_SURFACE_ID`, and `CMUX_SOCKET_PATH` (or `CMUX_SOCKET`), the bridge creates a private temporary directory inside the container and passes only `CMUX_PI_STATE_FILE` into the Pi process. Both cases start Pi through [`scripts/agents/exec.sh`](../../scripts/agents/exec.sh), as `just claude` does. Outside cmux, there is no state channel.

The `cmux-state` user extension from `coding-agent-config` publishes `idle`, `running`, or `closed` into that file. The bridge checks it once per second through a separate, noninteractive `docker exec`. It accepts only these three states, validates the host pane IDs as UUIDs, and sends cmux's `set_agent_lifecycle` and `set_status` socket commands scoped to the launching workspace and surface. The status key is `pi_sandbox`, not `pi`: cmux answers `OK` to `set_status pi`, but does not store the entry, because its own Pi integration keeps that key. The container gets no host socket, socket password, or pane-routing controls.

## Sleep prevention

On a macOS host, the bridge keeps the Mac awake while Pi works. When it reads `running`, it starts `/usr/bin/caffeinate -i -w <bridge PID>` on the host. When it reads `idle` or `closed`, and during cleanup, it stops that process. The `-w` flag also ends `caffeinate` when the bridge exits without cleanup, for example after `SIGKILL`. Pi inside the container cannot do this itself: a Linux container cannot hold a macOS sleep assertion.

The `-i` flag prevents idle system sleep only. The display can turn off, and lid-close sleep still occurs. The hold starts up to one second after the task starts, because the bridge samples the state once per second. Retries and queued work keep the hold, because `cmux-state` writes `idle` only after Pi settles. Outside cmux there is no state channel, so there is no sleep prevention. See `docs/runtime/macos-sleep.md` in `coding-agent-config` for manual `caffeinate` use.

## Session-to-surface mapping

The explicitly loaded naming extension publishes the Pi session UUID in its result file, even when AI naming is disabled. The host worker reads this identity every five seconds and writes a private mapping under `${XDG_STATE_HOME:-~/.local/state}/agent-cmux/`. The host supplies the container name and cmux surface UUID; the container cannot select either value. No transcript or title is stored in the mapping.

With **Titles = cmux**, Emacs `agent-changed-files` uses this mapping for a live Pi session in the matching container when cmux's native session registry has no matching title. It reads the current surface title from cmux, so manual title changes also appear after a scan. With **Titles = log**, the mapping is not used and the Pi session log is not changed.

`cas transcript '<title>'` also uses this mapping to find a live container Pi session by its current cmux surface or workspace title. It searches native cmux hook mappings for host agents and keeps the existing transcript-content search on both sides. Matching is a case-sensitive substring search. Multiple matches use the existing `fzf` picker.

No title history is saved, so closed sessions must be found through transcript contents or session IDs. If cmux is unavailable, transcript-content search still works.

Session replacement updates the identity. Missing or invalid identity data removes the previous mapping. Launcher exit removes the host file; a file left by a forced stop expires after 60 seconds. This mapping does not register a native cmux agent session. Existing launchers must be restarted to load the mapping code.

## Setup and authentication

Apply `coding-agent-config` with `just chezmoi` inside the container before using this launcher. Start a new `just pi <project>` session from the host's cmux pane; an existing session has no state channel.

Host prerequisites are `uv`, Docker, and a local cmux Unix socket. If cmux requires password authentication, supply `CMUX_SOCKET_PASSWORD` in the host environment; the bridge does not read macOS Keychain credentials.

## Errors and cleanup

The bridge retries temporary read and socket failures without writing over Pi's terminal UI. A successful poll clears the stored error. After five seconds without valid state, it records a missing-state error. If an error remains when Pi exits normally, it prints a short warning after the UI closes.

Normal exit, launcher `SIGTERM`, a closed terminal (`SIGHUP`), and a failed Docker process trigger cleanup: the bridge resets lifecycle to `unknown`, clears the Pi status, and removes its container directory. Ctrl+C still goes to Pi, so aborting a turn does not stop the bridge. `SIGKILL`, host shutdown, or an unreachable cmux socket can leave a stale indicator; cleanup errors are printed on the host. Sub-second transitions can be missed because the bridge samples the latest state instead of streaming every event.

The bridge does not call native Pi hooks or add a second completion notification. See [scope and limits](README.md#scope-and-limits) and [desktop notifications](notifications.md).

## Checks

Run from the sandbox repository root:

```bash
python3 scripts/test/pi-cmux.py
```

The checks cover the Unix socket protocol, workspace/surface routing, password authentication, state filtering, duplicate states, timeout recovery, deferred warnings, cleanup, session mapping validation and expiry records, naming permissions, title validation, the sleep hold for each state, and the non-cmux launch path. On macOS, one check also starts a real `caffeinate` and reads its assertion from `pmset -g assertions`. A live cmux test must run on the host. See [maintenance and removal](maintenance.md) for the replacement checklist.
