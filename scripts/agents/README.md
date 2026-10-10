# Agents

Start and manage the coding agents in the devcontainer.

| File          | Recipe                   | Runs                |
| ------------- | ------------------------ | ------------------- |
| `exec.sh`     | `claude`, `codex`, `omp` | Host                |
| `pi-cmux.py`  | `pi`                     | Host, with `uv run` |
| `sessions.sh` | `sessions`               | Host                |
| `update.sh`   | `update-agents`          | Host and container  |

`exec.sh` stops the agent in the container when the host terminal closes. `pi-cmux.py` starts Pi through `exec.sh` and sends Pi state to cmux, see [cmux notifications](../../docs/guides/cmux-notifications.md). Tests: [`../test/`](../test/).
