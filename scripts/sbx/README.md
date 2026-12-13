# Sbx

The scripts behind the larger `just sbx` recipes of [`sbx/mod.just`](../../sbx/mod.just), for Docker Sandboxes. The guide is [docs/guides/docker-sandboxes.md](../../docs/guides/docker-sandboxes.md).

| File            | Recipe                                         | Runs                        |
| --------------- | ---------------------------------------------- | --------------------------- |
| `create.sh`     | `create`                                       | Host                        |
| `git-config.sh` | `create`                                       | Sandbox                     |
| `projects.sh`   | `projects`, `resolve-project`, `mount-path`    | Host                        |
| `run.sh`        | `run`                                          | Host                        |
| `seed.sh`       | `seed`                                         | Host                        |
| `paths.py`      | `seed`                                         | Host                        |
| `top.sh`        | `top`                                          | Host                        |
| `agents.sh`     | `agents`                                       | Host                        |
| `herdr.sh`      | `herdr-add`, then the Herdr on the Mac         | Host                        |
| `home.sh`       | `home`, `create`                               | Host                        |
| `backup.sh`     | `backup`, `backups`, `restore`, `backup-check` | Host, restic in a container |

`create.sh` and `seed.sh` find the repository through git and not through `../..`: from a git worktree they use the kit folder, the compose override and `config/` of the main checkout. `seed.sh` runs `paths.py` on the folders that it copied. Tests: [`../test/sbx.py`](../test/sbx.py).

The small recipes stay in `mod.just`: `keys`, `ssh-dir`, `build`, and the recipes of [`cbx`](../../docs/guides/cbx.md) for the state, the sessions and the views of the sandbox. `projects.sh` prints its table of the mounts with `print_mounts` of [`../projects/lib.sh`](../projects/lib.sh). `sessions` runs [`../agents/sessions.sh`](../agents/sessions.sh), and `transcript` runs [`../agents/transcript.py`](../agents/transcript.py).

`top.sh` runs [`../container/agent-usage.py`](../container/agent-usage.py) in the sandbox, and stops the view there when the terminal closes. `backup.sh` backs up the shared folders of the kit, and asks with the list of `agents.sh` before a restore stops the sandbox. The devcontainer has its own backup script for its volumes, [`../container/backup.sh`](../container/backup.sh). Two more recipes run a program that does not depend on where it runs: `access-overview` sends [`../container/access-overview.sh`](../container/access-overview.sh) into the sandbox, and `update-agents` runs [`../agents/update.sh`](../agents/update.sh) on the Mac and in the sandbox.
