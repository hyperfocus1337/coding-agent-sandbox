# Container

Manage and inspect the running devcontainer.

| File                        | Recipe                                         | Runs                        |
| --------------------------- | ---------------------------------------------- | --------------------------- |
| `restart.sh`                | `restart`                                      | Host                        |
| `confirm-kill.sh`           | `stop`, `rm`, `restart`, `recreate`, `up`      | Host                        |
| `fix-volume-permissions.sh` | `fix-volume-permissions`                       | Host, `docker exec` as root |
| `backup.sh`                 | `backup`, `backups`, `restore`, `backup-check` | Host, restic in a container |
| `access-overview.sh`        | `access-overview`                              | Sent into the container     |
| `agent-usage.py`            | `agent-usage`, `agent-sessions`                | Sent into the container     |

The `just sbx` recipes `access-overview` and `top` send `access-overview.sh` and `agent-usage.py` into a sandbox of Docker Sandboxes too: the two scripts read only the system that they run in. See [`../sbx/`](../sbx/).

A script that is sent into the container runs as `bash -c` or `python3 -c` text. It cannot read files next to it or import local modules, so keep it in one file. Tests: [`../test/`](../test/).
