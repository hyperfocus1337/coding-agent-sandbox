# Sbx

The scripts behind the larger `just sbx` recipes of [`sbx/mod.just`](../../sbx/mod.just), for Docker Sandboxes. The guide is [docs/guides/docker-sandboxes.md](../../docs/guides/docker-sandboxes.md).

| File          | Recipe                                      | Runs |
| ------------- | ------------------------------------------- | ---- |
| `create.sh`   | `create`                                    | Host |
| `projects.sh` | `projects`, `resolve-project`, `mount-path` | Host |
| `run.sh`      | `run`                                       | Host |
| `seed.sh`     | `seed`                                      | Host |
| `paths.py`    | `seed`                                      | Host |

`create.sh` and `seed.sh` find the repository through git and not through `../..`: from a git worktree they use the kit folder, the compose override and `config/` of the main checkout. `seed.sh` runs `paths.py` on the folders that it copied. Tests: [`../test/sbx.py`](../test/sbx.py).

The small recipes stay in `mod.just`: `keys`, `ssh-dir`, `build`, and the recipes of [`cbx`](../../docs/guides/cbx.md) for the state, the sessions and the views of the sandbox. `projects.sh` prints its table of the mounts with `print_mounts` of [`../projects/lib.sh`](../projects/lib.sh). `sessions` runs [`../agents/sessions.sh`](../agents/sessions.sh), `transcript` runs [`../agents/transcript.py`](../agents/transcript.py), and `top` runs [`../container/agent-usage.py`](../container/agent-usage.py) in the sandbox.
