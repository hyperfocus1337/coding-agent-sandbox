# Sbx

The scripts behind the larger `just sbx` recipes of [`sbx/mod.just`](../../sbx/mod.just), for Docker Sandboxes. The guide is [docs/guides/docker-sandboxes.md](../../docs/guides/docker-sandboxes.md).

| File        | Recipe   | Runs |
| ----------- | -------- | ---- |
| `create.sh` | `create` | Host |
| `run.sh`    | `run`    | Host |
| `seed.sh`   | `seed`   | Host |
| `paths.py`  | `seed`   | Host |

`create.sh` and `seed.sh` find the repository through git and not through `../..`: from a git worktree they use the kit folder, the compose override and `config/` of the main checkout. `seed.sh` runs `paths.py` on the folders that it copied. The small recipes `keys`, `ssh-dir` and `build` stay in `mod.just`. Tests: [`../test/sbx.py`](../test/sbx.py).
