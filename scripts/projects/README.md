# Projects

Manage the project bind mounts under `/workspaces`. The recipes and `cas` call these scripts. See [mounting projects](../../docs/guides/mounting-projects.md).

| File         | Recipe                               | Does                                                        |
| ------------ | ------------------------------------ | ----------------------------------------------------------- |
| `add.sh`     | `add-project`                        | Adds a mount line to the compose override.                  |
| `rename.sh`  | `rename-project`                     | Renames the host directory and the mount together.          |
| `source.sh`  | `project-source`                     | Prints the host directory of a mounted project.             |
| `list.sh`    | `projects`                           | Lists the directories under `/workspaces` in the container. |
| `table.sh`   | `projects-table`, `projects-grouped` | Shows each mount with its group, state, and host directory. |
| `resolve.sh` | `resolve-project`                    | Changes a project name into its `/workspaces` path.         |
| `lib.sh`     | none, sourced                        | Holds the override path and the mount line format.          |

All scripts run on the host. `add.sh`, `rename.sh`, `source.sh`, and `table.sh` set `PROG`, then source `lib.sh`. Edit the mount line format only in `lib.sh`.
