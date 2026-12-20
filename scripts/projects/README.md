# Projects

Change the mount list of the sandbox, [`sbx/mounts.yml`](../../sbx/mounts.yml.example). The recipes and `cbx` call these scripts. See [cbx.md](../../docs/guides/cbx.md#mounts).

| File        | Recipe           | Does                                                                          |
| ----------- | ---------------- | ----------------------------------------------------------------------------- |
| `add.sh`    | `add-project`    | Adds a group or project mount line to the mount list.                         |
| `rename.sh` | `rename-project` | Renames a mount, or a repo in a group, on the host.                           |
| `source.sh` | `project-source` | Prints the host directory of a path in a mount.                               |
| `lib.sh`    | none, sourced    | Holds the path of the mount list, the mount line format, and the mount table. |

All scripts run on the host. `add.sh`, `rename.sh` and `source.sh` set `PROG`, then source `lib.sh`. Edit the mount line format only in `lib.sh`. [`../sbx/setup/host/projects.sh`](../sbx/setup/host/projects.sh) sources `lib.sh` too, and lists the projects and the mounts. The tests are in [`scripts/test/projects.py`](../test/projects.py).
