# Agents

Start and manage the coding agents in the devcontainer. `exec.sh` also starts the sessions of a sandbox of Docker Sandboxes, see [docker-sandboxes.md](../../docs/guides/docker-sandboxes.md#sessions).

| File            | Recipe                                    | Runs                                                 |
| --------------- | ----------------------------------------- | ---------------------------------------------------- |
| `exec.sh`       | `claude`, `codex`, `pi`, `omp`, `sbx run` | Host                                                 |
| `hc-awake.sh`   | none, a launchd agent runs it             | Host                                                 |
| `sessions.sh`   | `sessions`, `sbx sessions`                | Host                                                 |
| `transcript.py` | `transcript`, `sbx transcript`            | Host, and its search in the container or the sandbox |
| `update.sh`     | `update-agents`, `sbx update-agents`      | Host, and the container or the sandbox               |

`exec.sh` stops the agent in the container when the host terminal closes, [keeps the Mac awake](../../docs/guides/agent-sleep.md) while the agent works, and in Herdr keeps the command that [resumes the session](../../docs/guides/agent-resume.md) in a reopened tab. `transcript.py` searches the Claude, Codex, Pi and Oh My Pi transcripts on both sides and copies the one you pick to `/tmp/copied-sessions/` on the other side. With `AGENT_RUNTIME=sbx`, which `just sbx transcript` sets, the other side is the sandbox. `hc-awake.sh` keeps the Mac awake for the agents that herdr-core starts in the container, which do not go through `exec.sh`. Tests: [`../test/`](../test/).
