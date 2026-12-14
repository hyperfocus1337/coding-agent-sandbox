# Resume an agent session in a reopened Herdr tab

A closed terminal tab hangs up the agent, so [`scripts/agents/exec.sh`](../../scripts/agents/exec.sh) stops the agent in the sandbox. The transcripts stay in the shared folders of the [agent-state kit](../sandboxes/folders.md#agent-state). In Herdr, `exec.sh` also keeps a resume command in the terminal label `coding-agent-sandbox.resume`, with `hc label`. The `reopen-tab` mod of the coding-agent-config repository records the label while the tab is open, and ⌘⇧T runs the command in the reopened tab as `fish -C '<command>'`. So the tab gets back into the session that it showed.

Herdr keeps its terminals running when it quits, so a Herdr quit does not hang up the agent. Outside Herdr (`HC_TERMINAL_ID` is not set), `exec.sh` keeps nothing.

[`cbx`](cbx.md#herdr) sets the commands that `exec.sh` keeps, and they start with `cbx resume`. The same `exec.sh` keeps the label for the devcontainer, with commands of `cas`: the coding-agent-container repository has that guide.

## What the label keeps

The caller names up to two host commands in the environment of `exec.sh`. A plain `just sbx run` sets neither and keeps nothing.

| Variable          | Kept                                      | Example from `cbx`                                          |
| ----------------- | ----------------------------------------- | ----------------------------------------------------------- |
| `AGENT_RESUME`    | From the start                            | `cbx resume claude /Users/me/Repositories/acme/renovate`    |
| `AGENT_RESUME_ID` | Once the session has a saved user message | `cbx resume claude {} /Users/me/Repositories/acme/renovate` |

The project in the command is its folder on the Mac. `cbx` sets `AGENT_RESUME` only for a session that it resumes. A new session has nothing to resume before its first message, so its tab keeps no command until then, and an older label of that tab is removed.

`{}` is the session id. Every 5 seconds, `exec.sh` asks the sandbox which session the agent is in, with the same probe that [keeps the Mac awake](agent-sleep.md). The id changes on `/clear` and `/new`, and when the agent switches to another session. The id comes from the sandbox and goes into a command that the host runs, so `exec.sh` takes it only when it is a strict UUID.

| Agent    | Session id from                                                              | Saved when                                            |
| -------- | ---------------------------------------------------------------------------- | ----------------------------------------------------- |
| Claude   | `~/.claude/sessions/<pid>.json`                                              | its transcript holds a user message                   |
| Pi       | `/tmp/agent-state/<AGENT_EXEC_ID>.session`, from the `agent-state` extension | `~/.pi/agent/sessions/*/*_<id>.jsonl` exists          |
| Codex    | the same file, from the `UserPromptSubmit` hook                              | `~/.codex/sessions/*/*/*/rollout-*-<id>.jsonl` exists |
| Oh My Pi | nothing                                                                      |                                                       |
| Freehand | nothing                                                                      |                                                       |

Oh My Pi and Freehand publish no session id that `exec.sh` reads. So `cbx` sets `AGENT_RESUME` for each session of these two, also a new one: `cbx resume omp <project>`, which continues the newest session of the project. When two sessions run in one project, both tabs come back in the newest one.

## When the label stays

| End of the session                               | Label   |
| ------------------------------------------------ | ------- |
| Hangup: tab closed                               | Stays   |
| The sandbox stopped: stop, restart, Mac shutdown | Stays   |
| The agent exited, and the sandbox runs           | Removed |

After a stop, ⌘⇧T runs the command for a sandbox that is down, and `cbx` starts the sandbox with no question. When you then run another command in that tab and close it, ⌘⇧T still runs the label.

## Security

`exec.sh` runs on the Mac and sets the label there. `reopen-tab` runs only a label that starts with `cas resume ` or `cbx resume `. The one part of the command that comes from the sandbox is the session id, which `exec.sh` takes only as a strict UUID.

The image has `hc` (herdr-core). A host Herdr that adds the sandbox as a machine (`just sbx herdr-add`) gives the programs in the sandbox a connection to the host core. What that connection permits was checked for the devcontainer only: the Herdr guide of the coding-agent-container repository has the results.
