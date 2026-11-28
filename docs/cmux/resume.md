# Resume after a cmux quit

A cmux quit hangs up every terminal, so [`scripts/agents/exec.sh`](../../scripts/agents/exec.sh) stops the agents in the container. The transcripts stay in the named volumes. In cmux, `exec.sh` also keeps a resume command on the surface, and cmux runs that command when it opens the surface again. So each surface gets back into the session that it showed.

## What the surface keeps

The caller names up to two host commands in the environment of `exec.sh`. A plain `just claude` sets neither and keeps nothing.

| Variable          | Kept                                      | Example from `cas`                          |
| ----------------- | ----------------------------------------- | ------------------------------------------- |
| `AGENT_RESUME`    | From the start                            | `cas resume claude groups/acme/renovate`    |
| `AGENT_RESUME_ID` | Once the session has a saved user message | `cas resume claude {} groups/acme/renovate` |

`cas` sets `AGENT_RESUME` only for a session that it resumes. A new session has nothing to resume before its first message, so its surface keeps no command until then, and an older command of that surface is removed.

`{}` is the session id. Every 5 seconds, `exec.sh` asks the container which session the agent is in. Claude has `~/.claude/sessions/<pid>.json` for each process, and Pi gets the id from the [naming extension](auto-naming.md). The id changes on `/clear` and when the agent switches to another session. The id comes from the container and goes into a command that the host runs, so `exec.sh` takes it only when it is a strict UUID.

Codex and Oh My Pi publish no session id. Their surface keeps `cas resume <agent> <project>`, which continues the newest session of the project. When two sessions run in one project, both surfaces come back in the newest one.

## When the command stays

| End of the session                                 | Command |
| -------------------------------------------------- | ------- |
| Hangup: cmux quit, surface closed                  | Stays   |
| The container stopped: stop, restart, Mac shutdown | Stays   |
| The agent exited, and the container runs           | Removed |

After a stop, a cmux relaunch runs the command in a container that is down, and `cas` asks to start it.

## Herdr

In a Herdr terminal (`HC_TERMINAL_ID` is set), `exec.sh` keeps the same command in the terminal label `coding-agent-sandbox.resume`, with `hc label`. The rules of [When the command stays](#when-the-command-stays) apply: a closed tab keeps the label, and an agent that exited while the container runs removes it. Herdr keeps its terminals running when it quits, so a Herdr quit does not hang up the agent.

Herdr itself runs no resume command. The `reopen-tab` mod of the chezmoi repository records the label while the tab is open, and ⌘⇧T runs the command in the reopened tab as `fish -C '<command>'`. When a terminal has both `CMUX_SURFACE_ID` and `HC_TERMINAL_ID`, both hosts keep the command.

The container has no `hc` and no access to the Herdr socket, so only `exec.sh` on the host sets the label. The session ID in it is a strict UUID, as in cmux, and `reopen-tab` runs only a label that starts with `cas resume `.

Pi gets its session ID from the naming extension, which [`pi-cmux.py`](../../scripts/cmux/pi-cmux.py) starts only in cmux. So in Herdr, a new Pi session keeps no label, and a resumed one keeps its `AGENT_RESUME` command.

A stopped container keeps the label on the terminal, as cmux keeps its command. When you then run another command in that tab and close it, ⌘⇧T still runs the label.

## Approve once

cmux runs a resume command only after you approve it. The approval holds for every command that starts with the words you approved. Every command that `cas` keeps starts with `cas resume`, so approve a bare `cas resume` once. cmux then runs no other `cas` command, such as `cas --recreate`, on its own. In cmux 0.65.2:

1. In a cmux terminal, run:

   ```sh
   cmux surface resume set --kind agent --source coding-agent-sandbox --name "cas resume" --cwd=" " --shell "cas resume"
   ```

2. Right-click the terminal text (not the tab), then Resume Commands, Edit, and OK on the unchanged command.
3. In the Allow Resume Command dialog, choose Auto-Restore.
4. Remove the bare `cas resume` from that surface:

   ```sh
   cmux surface resume clear
   ```

Later cmux releases have Review Approval in the same menu in place of Edit and OK.

## Limits

- cmux runs the command as soon as the surface opens. When the Docker daemon is not up yet, for example right after a login, `cas` prints that it cannot reach it, and the surface keeps its command. When Docker runs, type `cmux restore --surface` in that surface to run it again.
- When several surfaces open with the container down, each one asks to start it.
