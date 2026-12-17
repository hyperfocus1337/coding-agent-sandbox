# Sbx

The scripts behind the larger `just sbx` recipes of [`sbx/mod.just`](../../sbx/mod.just), for Docker Sandboxes. The guide is [docs/sandboxes](../../docs/sandboxes/README.md).

| File                 | Recipe                                                    | Runs                        |
| -------------------- | --------------------------------------------------------- | --------------------------- |
| `create.sh`          | `create`                                                  | Host                        |
| `git-config.sh`      | `create`                                                  | Sandbox                     |
| `projects.sh`        | `projects`, `resolve-project`, `mount-path`               | Host                        |
| `run.sh`             | `run`                                                     | Host                        |
| `seed.sh`            | `seed`                                                    | Host                        |
| `paths.py`           | `seed`                                                    | Host                        |
| `top.sh`             | `top`                                                     | Host                        |
| `agent-usage.py`     | `top`                                                     | Sent into the sandbox       |
| `access-overview.sh` | `access-overview`                                         | Sent into the sandbox       |
| `agents.sh`          | `agents`                                                  | Host                        |
| `herdr.sh`           | `herdr-add`, then the Herdr on the Mac                    | Host                        |
| `home.sh`            | `home`, `create`                                          | Host                        |
| `backup.sh`          | `backup`, `backups`, `restore`, `backup-check`            | Host, restic in a container |
| `cloud.sh`           | `cloud create`, `cloud move`, `cloud push`, `cloud fetch` | Host                        |
| `cloud-image.sh`     | `cloud image`                                             | Host                        |

`create.sh` and `seed.sh` find the repository through git and not through `../..`: from a git worktree they use the kit folder, the mount list and `config/` of the main checkout. `seed.sh` runs `paths.py` on the folders that it copied. Tests: [`../test/sbx.py`](../test/sbx.py).

The small recipes stay in the recipe files: the cloud recipes with one `sbx` command in [`sbx/cloud.just`](../../sbx/cloud.just), and in `mod.just` `keys`, `ssh-dir`, `build`, and the recipes of [`cbx`](../../docs/guides/cbx.md) for the state, the sessions and the views of the sandbox. `projects.sh` prints its table of the mounts with `print_mounts` of [`../projects/lib.sh`](../projects/lib.sh). `sessions` runs [`../agents/sessions.sh`](../agents/sessions.sh), and `transcript` runs [`../agents/transcript.py`](../agents/transcript.py).

`top.sh` runs [`agent-usage.py`](agent-usage.py) in the sandbox, and stops the view there when the terminal closes. `backup.sh` backs up the shared folders of the kit, and asks with the list of `agents.sh` before a restore stops the sandbox. `access-overview` sends [`access-overview.sh`](access-overview.sh) into the sandbox, and `update-agents` runs [`../agents/update.sh`](../agents/update.sh) on the Mac and in the sandbox.
