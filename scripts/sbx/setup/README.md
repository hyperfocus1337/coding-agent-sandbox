# Setup

Scripts that create the sandbox and fill it.

| File              | Recipe                                      | Runs    |
| ----------------- | ------------------------------------------- | ------- |
| `create.sh`       | `create`                                    | Host    |
| `pull.sh`         | `pull-template`                             | Host    |
| `template.sh`     | `create`, `pull-template`                   | Host    |
| `git-config.sh`   | `create`                                    | Sandbox |
| `agent-config.sh` | `create`                                    | Sandbox |
| `home.sh`         | `home`, `create`                            | Host    |
| `seed.sh`         | `seed`                                      | Host    |
| `paths.py`        | `seed`                                      | Host    |
| `projects.sh`     | `projects`, `resolve-project`, `mount-path` | Host    |

`create.sh`, `seed.sh` and `projects.sh` find the repository through git, not through a relative path: from a git worktree they use the kit folder, the mount list and `config/` of the main checkout. `create.sh` and `pull.sh` source `template.sh`, which gives a registry image at the digest of its tag. `seed.sh` runs `paths.py` on the folders that it copied. `projects.sh` prints its table of the mounts with `print_mounts` of [`../../projects/lib.sh`](../../projects/lib.sh).
