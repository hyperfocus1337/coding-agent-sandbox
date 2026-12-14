# Keep the Mac awake while an agent works

When the Mac sleeps, the sandbox pauses, and every agent in it stops with it. Locking the Mac is not a problem, but idle sleep is. [`scripts/agents/exec.sh`](../../scripts/agents/exec.sh), which starts each session of `just sbx run`, therefore holds `caffeinate -i` on the Mac while the agent of its session works. When the agent waits for your next prompt, `exec.sh` lets the Mac sleep again.

## How it works

Every 5 seconds, `exec.sh` asks the sandbox with `sbx exec` whether the agent works. It finds the agent by the `AGENT_EXEC_ID` mark that it gives each session. The agents report in different ways:

| Agent    | Reports through                                                                                          | Set up in           |
| -------- | -------------------------------------------------------------------------------------------------------- | ------------------- |
| Claude   | `"status":"busy"` in `~/.claude/sessions/<pid>.json`, which Claude Code keeps for each process           | Claude Code itself  |
| Pi       | `/tmp/agent-state/<AGENT_EXEC_ID>.state`, which the `agent-state` extension writes                       | coding-agent-config |
| Codex    | the same file, which `~/.codex/hooks/agent-state.sh` writes from the `UserPromptSubmit` and `Stop` hooks | coding-agent-config |
| Oh My Pi | nothing: no sleep prevention                                                                             |                     |
| Freehand | nothing: no sleep prevention                                                                             |                     |

While the state is `working`, `exec.sh` runs `caffeinate -i -w <pid of exec.sh>`. When the state goes back to `idle`, or the session ends or hangs up, it stops `caffeinate`. The `-w` flag ends `caffeinate` with `exec.sh`, also when a SIGKILL skips the cleanup. Outside macOS there is no `caffeinate`, so `exec.sh` holds nothing.

The same probe gives the session id for the [resume label](agent-resume.md) in Herdr.

In a check on 2026-12-13, the `caffeinate` assertion was present while an agent in a sandbox worked. The behavior of a sandbox during a forced sleep of the Mac, such as a closed lid, is not checked. The same `exec.sh` does this for the devcontainer, with `docker exec`: the coding-agent-container repository has that guide.

## Check it

While an agent works, run this on the Mac:

```sh
pmset -g assertions | grep caffeinate
```

One line for each working session shows a `PreventUserIdleSystemSleep` assertion from `caffeinate`. It goes away within 5 seconds after the agent stops.

## Agents that herdr-core starts

An agent that herdr-core (`hc`) starts in the sandbox does not go through `exec.sh`: a tab on the `sbx` machine in the Herdr window, or a helper of another agent. See [Herdr](../sandboxes/connections.md#herdr) for the machine. [`scripts/agents/hc-awake.sh`](../../scripts/agents/hc-awake.sh) covers these agents. It runs on the Mac, and every 5 seconds it reads the terminals of the host core with `hc ls --json`. While a terminal of the machine reports the status `working`, it holds `caffeinate -i`.

One assertion covers all terminals of the machine, and it stays until the last one stops work. The script does not run `hc` when no core process runs, because each `hc` command starts a stopped core.

The launchd agent `local.hyperfocus.hc-awake` of the chezmoi repository starts the script for the machine `sbx` at login and keeps it running. Its log is `~/Library/Logs/hc-awake.error.log`. To run it by hand:

```sh
scripts/agents/hc-awake.sh sbx
```

Without a name, the script watches the machine `sandbox`, which is the name of the devcontainer.

Oh My Pi reports its status to `hc`, so here it gets sleep prevention too.

## Limits

- A turn shorter than 5 seconds can go unseen, which does not matter for idle sleep.
- While Claude waits for your answer to a question (`"status":"waiting"`), the Mac can sleep. Claude does no work then, and the session continues after the Mac wakes.
- Claude's session file is internal to Claude Code. If an update changes it, Claude sessions get no sleep prevention, and their resume label stays at the launch command.
- Codex runs a new hook only after you trust it in the Codex TUI.
- `-i` prevents idle sleep only. Closing the lid or choosing Sleep still sleeps the Mac.
- The Mac keeps its own idle sleep settings for the display, so the display can turn off.

coding-agent-config describes the other ways to keep the Mac awake in `docs/runtime/macos-sleep.md`.
