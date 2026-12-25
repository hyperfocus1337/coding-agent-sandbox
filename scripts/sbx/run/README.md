# Run

Scripts that start agents in the sandbox and show what runs there.

| File             | Recipe                                 | Runs                  |
| ---------------- | -------------------------------------- | --------------------- |
| `run.sh`         | `run`                                  | Host                  |
| `agents.sh`      | `agents`                               | Host                  |
| `scratch.sh`     | `scratch`                              | Host                  |
| `top.sh`         | `top`                                  | Host                  |
| `agent-usage.py` | `top`                                  | Sent into the sandbox |
| `herdr.sh`       | `herdr-add`, then the Herdr on the Mac | Host                  |
| `sshd.sh`        | `sshd`, or a launchd agent             | Host                  |

`run.sh` starts the agent with [`../../agents/exec.sh`](../../agents/exec.sh). `top.sh` runs `agent-usage.py` in the sandbox, and stops the view there when the terminal closes. Herdr keeps the path of `herdr.sh` that `just sbx herdr-add` gave it: after a move of the file, run that recipe again.
