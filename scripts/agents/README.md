# Agents

Start and manage the coding agents in the devcontainer.

| File            | Recipe                         | Runs                                  |
| --------------- | ------------------------------ | ------------------------------------- |
| `exec.sh`       | `claude`, `codex`, `pi`, `omp` | Host                                  |
| `sessions.sh`   | `sessions`                     | Host                                  |
| `transcript.py` | `transcript`                   | Host, and its search in the container |
| `update.sh`     | `update-agents`                | Host and container                    |

`exec.sh` stops the agent in the container when the host terminal closes, [keeps the Mac awake](../../docs/guides/agent-sleep.md) while the agent works, and in Herdr keeps the command that [resumes the session](../../docs/guides/agent-resume.md) in a reopened tab. `transcript.py` searches the Claude, Codex, Pi and Oh My Pi transcripts on both sides and copies the one you pick to `/tmp/copied-sessions/` on the other side. Tests: [`../test/`](../test/).
