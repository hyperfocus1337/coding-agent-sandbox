# Docker Sandboxes (sbx)

The files that run the agent image in [Docker Sandboxes](https://docs.docker.com/ai/sandboxes/). The guide is [docs/sandboxes](../docs/sandboxes/README.md).

| Path                                     | Contents                                                                                  |
| ---------------------------------------- | ----------------------------------------------------------------------------------------- |
| [`mod.just`](mod.just)                   | The `just sbx` recipes.                                                                   |
| [`kits/agent-state/`](kits/agent-state/) | Kit that keeps agent logins, settings and history, and forwards the SSH agent of the Mac. |

## Recipes

Run them from the repository. `just sbx` lists them. They use the sandbox `coding-agent-sandbox`, or the one that `SBX_NAME` names.

| Recipe                                      | Does                                                                         |
| ------------------------------------------- | ---------------------------------------------------------------------------- |
| `just sbx run <agent> [folder] [arguments]` | Loads the SSH keys, then starts an agent in the sandbox, in a folder.        |
| `just sbx create`                           | Creates the sandbox with the folders of the mount list, `mounts.yml`.        |
| `just sbx seed`                             | Fills the agent state, the git identity, the SSH files and the GitHub token. |
| `just sbx keys`                             | Loads the keys of `SBX_SSH_KEYS` (`.env`) into the SSH agent of the Mac.     |
| `just sbx ssh-dir`                          | Prints the folder on the Mac that the sandboxes mount at `~/.ssh`.           |
| `just sbx build`                            | Builds the template from `Dockerfile.sbx` and loads it into `sbx`.           |
| `just sbx outdated`                         | Tells whether the registry has a newer template than the one of the sandbox. |
| `just sbx pull-template`                    | Gets the template of a registry into `sbx`, before a create needs it.        |
| `just sbx cloud create <name> [folder]`     | Creates a sandbox in the cloud of Docker, with the repository of a folder.   |
| `just sbx cloud move [folder]`              | Moves the disk of the sandbox to the cloud.                                  |

Do not move or rename `kits/agent-state`: `sbx` finds the stored agent state by the absolute path of that folder.
