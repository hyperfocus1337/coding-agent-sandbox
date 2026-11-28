# Agents

Start and manage the coding agents in the devcontainer.

| File            | Recipe                   | Runs                                  |
| --------------- | ------------------------ | ------------------------------------- |
| `exec.sh`       | `claude`, `codex`, `omp` | Host                                  |
| `sessions.sh`   | `sessions`               | Host                                  |
| `transcript.py` | `transcript`             | Host, and its search in the container |
| `update.sh`     | `update-agents`          | Host and container                    |

`exec.sh` stops the agent in the container when the host terminal closes, and in cmux and Herdr keeps the command that [resumes the session](../../docs/cmux/resume.md) after a cmux quit or a reopened Herdr tab. The [cmux scripts](../cmux/) also start Pi through `exec.sh`. `transcript.py` searches the Claude, Codex, Pi and Oh My Pi transcripts on both sides and copies the one you pick to `/tmp/copied-sessions/` on the other side. Tests: [`../test/`](../test/).
