# Adapter maintenance and removal

[cmux integration](README.md) | [Pi lifecycle](pi-lifecycle.md) | [AI naming](auto-naming.md)

## Upstream review

The upstream review checked stable v0.65.2, published October 16, 2026, and the current `main` documentation and socket handlers. Native Pi hooks provide lifecycle, session restore, and tool telemetry, but the reviewed documentation does not describe a replacement for this launcher's local `docker exec` state channel. The [naming host API checks](auto-naming.md#checks-and-validation) passed on build 111; live lifecycle and end-to-end AI generation checks remain separate.

Review this adapter after cmux updates that mention Pi, Docker/devcontainers, remote relays, or agent hooks. Check the [releases](https://github.com/manaflow-ai/cmux/releases), [agent hook documentation](https://github.com/manaflow-ai/cmux/blob/main/docs/agent-hooks.md), and [remote relay documentation](https://github.com/manaflow-ai/cmux/blob/main/daemon/remote/README.md). A release note starts a review; it is not sufficient evidence to remove the bridge.

## Replacement checklist

On the host, disable this bridge and test the upstream replacement with the same devcontainer launcher. Record the cmux version, replacement configuration, and results. Remove the bridge only when all checks pass:

- [ ] Pi inside the devcontainer reports running and idle to the correct cmux pane.
- [ ] Two concurrent sessions cannot update each other's indicators.
- [ ] Normal exit, terminal close, and container termination clear the indicator.
- [ ] Abort, retry, and queued work do not produce a false idle state.
- [ ] Completion notifications are not duplicated.
- [ ] AI workspace and surface titles work, respect the naming setting, and preserve manual names.
- [ ] Session resume is container-aware or explicitly disabled, with no invalid host resume commands.
- [ ] The replacement preserves isolation from the host socket and credentials, with routing limited to the owning pane.

## Removal steps

When these checks pass:

1. Remove `scripts/agents/pi-cmux.py`, `scripts/agents/pi-cmux-naming.ts`, and their test files from this repository.
2. Remove the `cmux-state` extension and its tests from `coding-agent-config`.
3. Change `just pi` to use the replacement while retaining `scripts/agents/exec.sh` for process cleanup.
4. Remove `CMUX_PI_STATE_FILE` handling and update both repositories' documentation.
5. Keep the [notification extension](notifications.md#pi) unless the replacement provides completion notifications.

If running/idle indicators and AI titles are no longer required, the bridge can be removed without a replacement. The OSC completion notification extension is independent of it.
