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

`{}` is the session id. Every 5 seconds, `exec.sh` asks the container which session the agent is in, with the same probe that [keeps the Mac awake](agent-sleep.md). The id changes on `/clear` and `/new`, and when the agent switches to another session. The id comes from the container and goes into a command that the host runs, so `exec.sh` takes it only when it is a strict UUID.

| Agent    | Session id from                                                              | Saved when                                            |
| -------- | ---------------------------------------------------------------------------- | ----------------------------------------------------- |
| Claude   | `~/.claude/sessions/<pid>.json`                                              | its transcript holds a user message                   |
| Pi       | `/tmp/agent-state/<AGENT_EXEC_ID>.session`, from the `agent-state` extension | `~/.pi/agent/sessions/*/*_<id>.jsonl` exists          |
| Codex    | the same file, from the `UserPromptSubmit` hook                              | `~/.codex/sessions/*/*/*/rollout-*-<id>.jsonl` exists |
| Oh My Pi | nothing                                                                      |                                                       |

Oh My Pi publishes no session id. Its tab keeps the `AGENT_RESUME` command of a resumed session, such as `cas resume omp <project>`, which continues the newest session of the project. A new Oh My Pi session keeps no label. When two sessions run in one project, both tabs come back in the newest one.

## When the label stays

| End of the session                                 | Label   |
| -------------------------------------------------- | ------- |
| Hangup: tab closed                                 | Stays   |
| The container stopped: stop, restart, Mac shutdown | Stays   |
| The agent exited, and the container runs           | Removed |

After a stop, ⌘⇧T runs the command in a container that is down, and `cas` asks to start it. When you then run another command in that tab and close it, ⌘⇧T still runs the label.

## Security

The image has `hc` (herdr-core), but the container has no access to the Herdr socket of the host, so only `exec.sh` on the host sets the label. `reopen-tab` runs only a label that starts with `cas resume `.

A host Herdr that adds the container as a machine (`hc machine add --via 'docker exec -i -u user <container> sh -c'`) starts a core in the container and connects to it. Checked with `hc` 0.1.23 on 2026-12-10, a process in the container then has this access to the host core:

| Host terminal                                  | `get`, `read`, `send`, `wait` | `label` and other commands |
| ---------------------------------------------- | ----------------------------- | -------------------------- |
| Started a terminal in the container (a parent) | Allowed                       | Denied                     |
| Other terminals                                | Denied                        | Denied                     |

So the label stays safe, but an agent in the container can read the screen of a parent terminal and type into it. A parent keeps this access after its container terminal ends. A terminal started with `hc run --on <machine> --no-parent` gives its host terminal no parent role, so the container cannot reach that host terminal. Use `--no-parent`, or start container terminals only from a host terminal that you accept this access for.
