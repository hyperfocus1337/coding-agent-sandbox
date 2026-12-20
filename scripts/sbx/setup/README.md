# Setup

Scripts that create the sandbox and fill it. The folder of a script tells where it runs:

| Folder     | Runs                                                                     |
| ---------- | ------------------------------------------------------------------------ |
| `host/`    | On the Mac. `/bin/bash` of macOS is version 3.2, which has no `mapfile`. |
| `sandbox/` | In the sandbox, through `sbx exec`. `HOME` is `/home/agent`, on Linux.   |

| File                      | Recipe                                      |
| ------------------------- | ------------------------------------------- |
| `host/create.sh`          | `create`                                    |
| `host/pull.sh`            | `pull-template`                             |
| `host/template.sh`        | `create`, `pull-template`                   |
| `host/home.sh`            | `home`, `create`                            |
| `host/seed.sh`            | `seed`                                      |
| `host/paths.py`           | `seed`                                      |
| `host/projects.sh`        | `projects`, `resolve-project`, `mount-path` |
| `sandbox/git-config.sh`   | `create`                                    |
| `sandbox/agent-config.sh` | `create`                                    |

`create.sh`, `seed.sh` and `projects.sh` find the repository through git, not through a relative path: from a git worktree they use the kit folder, the mount list and `config/` of the main checkout. `create.sh` and `pull.sh` source `template.sh`, which gives a registry image at the digest of its tag. `create.sh` runs the two scripts of `sandbox/` in a new sandbox. `seed.sh` runs `paths.py` on the folders that it copied. `projects.sh` prints its table of the mounts with `print_mounts` of [`../../projects/lib.sh`](../../projects/lib.sh).
