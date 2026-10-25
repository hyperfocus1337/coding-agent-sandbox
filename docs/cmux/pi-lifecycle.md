# Pi lifecycle bridge

[cmux integration](README.md) | [AI naming](auto-naming.md) | [Troubleshooting](troubleshooting.md)

## State channel

`just pi` runs [`scripts/agents/pi-cmux.py`](../../scripts/agents/pi-cmux.py) on the host through `uv run --script`. When the host has `CMUX_WORKSPACE_ID`, `CMUX_SURFACE_ID`, and `CMUX_SOCKET_PATH` (or `CMUX_SOCKET`), the bridge creates a private temporary directory inside the container and passes only `CMUX_PI_STATE_FILE` into the Pi process. Both cases start Pi through [`scripts/agents/exec.sh`](../../scripts/agents/exec.sh), as `just claude` does. Outside cmux, there is no state channel.

The `cmux-state` user extension from `coding-agent-config` publishes `idle`, `running`, or `closed` into that file. The bridge checks it once per second through a separate, noninteractive `docker exec`. It accepts only these three states, validates the host pane IDs as UUIDs, and sends cmux's `set_agent_lifecycle` and `set_status` socket commands scoped to the launching workspace and surface. The status key is `pi_sandbox`, not `pi`: cmux answers `OK` to `set_status pi`, but does not store the entry, because its own Pi integration keeps that key. The container gets no host socket, socket password, or pane-routing controls.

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

The checks cover the Unix socket protocol, workspace/surface routing, password authentication, state filtering, duplicate states, timeout recovery, deferred warnings, cleanup, naming permissions, title validation, and the non-cmux launch path. A live cmux test must run on the host. See [maintenance and removal](maintenance.md) for the replacement checklist.
