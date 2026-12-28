# Agents

Start and manage the coding agents in the sandbox, see [docs/sandboxes](../../docs/sandboxes/README.md#sessions).

| File            | Recipe                               | Runs                                |
| --------------- | ------------------------------------ | ----------------------------------- |
| `exec.sh`       | `sbx run`                            | Host                                |
| `hc-awake.sh`   | none, a launchd agent runs it        | Host                                |
| `sessions.sh`   | `sbx sessions`                       | Host                                |
| `transcript.py` | `sbx transcript`                     | Host, and its search in the sandbox |
| `update.sh`     | `update-agents`, `sbx update-agents` | Host, and the sandbox               |

`exec.sh` stops the agent in the sandbox when the host terminal closes, [keeps the Mac awake](../../docs/guides/agent-sleep.md) while the agent works, and in Herdr keeps the command that [resumes the session](../../docs/guides/agent-resume.md) in a reopened tab. `transcript.py` searches the Claude, Codex, Pi and Oh My Pi transcripts on both sides and copies the one you pick to `/tmp/copied-sessions/` on the other side, the Mac or the sandbox. `hc-awake.sh` keeps the Mac awake for the agents that herdr-core starts in the sandbox, which do not go through `exec.sh`. Tests: [`../test/`](../test/).
