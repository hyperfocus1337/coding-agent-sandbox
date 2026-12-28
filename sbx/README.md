# Docker Sandboxes (sbx)

The files that run the agent image in [Docker Sandboxes](https://docs.docker.com/ai/sandboxes/). The guide is [docs/sandboxes](../docs/sandboxes/README.md).

| Path                                       | Contents                                                                                                    |
| ------------------------------------------ | ----------------------------------------------------------------------------------------------------------- |
| [`mod.just`](mod.just)                     | The `just sbx` recipes.                                                                                     |
| [`cloud.just`](cloud.just)                 | The `just sbx cloud` recipes, for the cloud of Docker Sandboxes.                                            |
| [`kits/agent-state/`](kits/agent-state/)   | Kit that keeps agent logins, settings and history, and forwards the SSH agent of the Mac.                   |
| `mounts.yml`                               | The mount list: the folders that the sandbox mounts. It is not in git. `cbx add` and `cbx rename` write it. |
| [`mounts.yml.example`](mounts.yml.example) | The example to copy to `mounts.yml`.                                                                        |

Do not move or rename `kits/agent-state`: `sbx` finds the stored agent state by the absolute path of that folder.

## Template

A new sandbox takes the template that CI pushes to GHCR, `ghcr.io/hyperfocus1337/coding-agent-sandbox/template:latest`, at the digest that the tag has at the create. The image is private, so `docker` needs a login to `ghcr.io` and `sbx` needs a registry secret. `SBX_TEMPLATE` names another image in a registry, and an empty `SBX_TEMPLATE` takes the local template of `just sbx build`. See [The template of GHCR](../docs/sandboxes/template.md#the-template-of-ghcr).

A sandbox that exists does not change. `cbx --recreate` gets the newest template: it pulls the template first, then removes the sandbox and creates a new one.

## Recipes

Run them from the repository. `just sbx` lists them all, and [recipes.md](../docs/sandboxes/recipes.md) describes them. They use the sandbox `coding-agent-sandbox`, or the one that `SBX_NAME` names.

| Recipe                                      | Does                                                                                          |
| ------------------------------------------- | --------------------------------------------------------------------------------------------- |
| `just sbx run <agent> [folder] [arguments]` | Loads the SSH keys, then starts an agent in the sandbox, in a folder.                         |
| `just sbx create`                           | Creates the sandbox from the template, with the kit and the folders of `mounts.yml`.          |
| `just sbx start`, `stop`, `rm`, `status`    | Start, stop or remove the sandbox, or print its state.                                        |
| `just sbx seed`                             | Writes the git identity, the SSH files and the settings of `config/` into the shared folders. |
| `just sbx keys`                             | Loads the keys of `SBX_SSH_KEYS` (`.env`) into the SSH agent of the Mac.                      |
| `just sbx ssh-dir`                          | Prints the folder on the Mac that the sandboxes mount at `~/.ssh`.                            |
| `just sbx outdated`                         | Tells whether the registry has a newer template than the one of the sandbox.                  |
| `just sbx pull-template`                    | Gets the template of the registry into `sbx`, before a create needs it.                       |
| `just sbx build`                            | Builds the local template from `Dockerfile.sbx` and loads it into `sbx`.                      |

## Cloud recipes

The recipes of [`cloud.just`](cloud.just) run a sandbox in the cloud of Docker. `just sbx cloud` lists them, and [cloud.md](../docs/sandboxes/cloud.md) describes them. The cloud does not take the template of GHCR: it has an image limit of 3 GiB, so `cloud image` builds a smaller template.

| Recipe                                                          | Does                                                                                     |
| --------------------------------------------------------------- | ---------------------------------------------------------------------------------------- |
| `just sbx cloud image`                                          | Builds the cloud template and pushes it to the registry of `SBX_CLOUD_IMAGE`.            |
| `just sbx cloud create <name> [folder]`                         | Creates a cloud sandbox from that image, with the repository of a folder.                |
| `just sbx cloud move [folder]`                                  | Moves the disk of the sandbox to the cloud.                                              |
| `just sbx cloud return <name>`                                  | Moves the disk of a cloud sandbox to a new local sandbox.                                |
| `just sbx cloud ls`, `attach <name>`, `ttl <name>`, `rm <name>` | List the cloud sandboxes, open a terminal in one, show or extend its time, or remove it. |
| `just sbx cloud push <name> <folder>`, `fetch <name> <folder>`  | Take the repository of a folder to a cloud sandbox, or fetch its branches back.          |
