# Resume an agent session in a reopened Herdr tab

A closed terminal tab hangs up the agent, so [`scripts/agents/exec.sh`](../../scripts/agents/exec.sh) stops the agent in the container. The transcripts stay in the named volumes. In Herdr, `exec.sh` also keeps a resume command in the terminal label `coding-agent-sandbox.resume`, with `hc label`. The `reopen-tab` mod of the chezmoi repository records the label while the tab is open, and ⌘⇧T runs the command in the reopened tab as `fish -C '<command>'`. So the tab gets back into the session that it showed.

Herdr keeps its terminals running when it quits, so a Herdr quit does not hang up the agent. Outside Herdr (`HC_TERMINAL_ID` is not set), `exec.sh` keeps nothing.

## What the label keeps

The caller names up to two host commands in the environment of `exec.sh`. A plain `just claude` sets neither and keeps nothing.

| Variable          | Kept                                      | Example from `cas`                          |
| ----------------- | ----------------------------------------- | ------------------------------------------- |
| `AGENT_RESUME`    | From the start                            | `cas resume claude groups/acme/renovate`    |
| `AGENT_RESUME_ID` | Once the session has a saved user message | `cas resume claude {} groups/acme/renovate` |

`cas` sets `AGENT_RESUME` only for a session that it resumes. A new session has nothing to resume before its first message, so its tab keeps no command until then, and an older label of that tab is removed.

`{}` is the session id. Every 5 seconds, `exec.sh` asks the container which session the agent is in. Claude has `~/.claude/sessions/<pid>.json` for each process. The id changes on `/clear` and when the agent switches to another session. The id comes from the container and goes into a command that the host runs, so `exec.sh` takes it only when it is a strict UUID.

Codex, Pi and Oh My Pi publish no session id that `exec.sh` can read. Their tab keeps the `AGENT_RESUME` command of a resumed session, such as `cas resume <agent> <project>`, which continues the newest session of the project. A new session of these agents keeps no label. When two sessions run in one project, both tabs come back in the newest one.

## When the label stays

| End of the session                                 | Label   |
| -------------------------------------------------- | ------- |
| Hangup: tab closed                                 | Stays   |
| The container stopped: stop, restart, Mac shutdown | Stays   |
| The agent exited, and the container runs           | Removed |

After a stop, ⌘⇧T runs the command in a container that is down, and `cas` asks to start it. When you then run another command in that tab and close it, ⌘⇧T still runs the label.

## Security

The container has no `hc` and no access to the Herdr socket, so only `exec.sh` on the host sets the label. `reopen-tab` runs only a label that starts with `cas resume `.
