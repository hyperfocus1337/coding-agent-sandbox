# Maintenance

Scripts that back up the sandbox and report on it.

| File                 | Recipe                                         | Runs                        |
| -------------------- | ---------------------------------------------- | --------------------------- |
| `backup.sh`          | `backup`, `backups`, `restore`, `backup-check` | Host, restic in a container |
| `access-overview.sh` | `access-overview`                              | Sent into the sandbox       |

`backup.sh` backs up the shared folders of the kit. Before a restore stops the sandbox, it shows the agent sessions from [`../run/agents.sh`](../run/agents.sh) and asks.
