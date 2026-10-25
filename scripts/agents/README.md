# Agents

Start and manage the coding agents in the devcontainer.

| File                | Recipe                   | Runs                                  |
| ------------------- | ------------------------ | ------------------------------------- |
| `exec.sh`           | `claude`, `codex`, `omp` | Host                                  |
| `pi-cmux.py`        | `pi`                     | Host, with `uv run`                   |
| `pi-cmux-naming.ts` | `pi`                     | Pi extension inside the container     |
| `sessions.sh`       | `sessions`               | Host                                  |
| `transcript.py`     | `transcript`             | Host, and its search in the container |
| `update.sh`         | `update-agents`          | Host and container                    |

`exec.sh` stops the agent in the container when the host terminal closes. `pi-cmux.py` starts Pi through `exec.sh` and sends Pi state and optional generated titles to cmux, see [cmux notifications](../../docs/guides/cmux-notifications.md). `transcript.py` searches the Claude, Codex, Pi and Oh My Pi transcripts on both sides and copies the one you pick to `/tmp/copied-sessions/` on the other side. Tests: [`../test/`](../test/).
