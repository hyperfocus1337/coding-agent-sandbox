# Projects

Manage the group and project bind mounts under `/workspaces`. The recipes and `cas` call these scripts. See [mounting projects](../../docs/guides/mounting-projects.md).

| File         | Recipe                               | Does                                                                         |
| ------------ | ------------------------------------ | ---------------------------------------------------------------------------- |
| `add.sh`     | `add-project`                        | Adds a group or project mount line to the compose override.                  |
| `rename.sh`  | `rename-project`                     | Renames a mount, or a repo in a group, on the host.                          |
| `source.sh`  | `project-source`                     | Prints the host directory of a path in a mount.                              |
| `list.sh`    | `projects`                           | Lists the project keys in the container.                                     |
| `table.sh`   | `projects-table`, `projects-grouped` | Shows each mount with its kind, state, and host directory.                   |
| `resolve.sh` | `resolve-project`                    | Changes a project name into its path below `/workspaces`.                    |
| `lib.sh`     | none, sourced                        | Holds the override path, the mount line format, and the table of the mounts. |

All scripts run on the host. `add.sh`, `rename.sh`, `source.sh`, and `table.sh` set `PROG`, then source `lib.sh`. Edit the mount line format only in `lib.sh`. [`../sbx/projects.sh`](../sbx/projects.sh) sources `lib.sh` too, for the projects and the mounts of a sandbox of Docker Sandboxes. The tests are in [`scripts/test/projects.py`](../test/projects.py).
