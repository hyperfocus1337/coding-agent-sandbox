# Docker Sandboxes (sbx)

The files that run the agent image in [Docker Sandboxes](https://docs.docker.com/ai/sandboxes/), an experiment next to the devcontainer. The guide is [docs/guides/docker-sandboxes.md](../docs/guides/docker-sandboxes.md).

| Path                                     | Contents                                                                                  |
| ---------------------------------------- | ----------------------------------------------------------------------------------------- |
| [`mod.just`](mod.just)                   | The `just sbx` recipes.                                                                   |
| [`kits/agent-state/`](kits/agent-state/) | Kit that keeps agent logins, settings and history, and forwards the SSH agent of the Mac. |

## Recipes

Run them from the repository. `just sbx` lists them.

| Recipe                                       | Does                                                                |
| -------------------------------------------- | ------------------------------------------------------------------- |
| `just sbx run <agent> [project] [arguments]` | Loads the SSH keys, then starts an agent in a sandbox on a project. |
| `just sbx keys`                              | Loads the keys of `SBX_SSH_KEYS` (`.env`) into the SSH agent.       |
| `just sbx shell <name>`                      | Opens a fish shell in a sandbox.                                    |
| `just sbx ssh-dir`                           | Prints the folder on the Mac that the sandboxes mount at `~/.ssh`.  |
| `just sbx build`                             | Builds the template from `Dockerfile.sbx` and loads it into `sbx`.  |

Do not move or rename `kits/agent-state`: `sbx` finds the stored agent state by the absolute path of that folder.
