# Docker Sandboxes

[Docker Sandboxes](https://docs.docker.com/ai/sandboxes/) (the `sbx` CLI) runs an agent in a microVM. This repository runs its `agent` image as an `sbx` template. The devcontainer of the coding-agent-container repository runs the same image with docker compose, and it does not use the template.

## Pages

| Page                             | Topic                                                                       |
| -------------------------------- | --------------------------------------------------------------------------- |
| [recipes.md](recipes.md)         | The `just sbx` recipes, the updates, and the marks of the sandbox.          |
| [folders.md](folders.md)         | The folders of the Mac in the sandbox, the agent state, and its backup.     |
| [connections.md](connections.md) | The SSH keys, the Docker in the sandbox, the ports, and Herdr.              |
| [workaround.md](workaround.md)   | The SSH server that shows the sandbox in the Herdr app of a phone.          |
| [cloud.md](cloud.md)             | Sandboxes in the cloud of Docker.                                           |
| [template.md](template.md)       | What `Dockerfile.sbx` adds to the image, the measured cost, and the limits. |

## Setup

Do these steps one time. `sbx` needs macOS 14 or later on Apple silicon, and a Docker account.

```bash
brew tap docker/tap
brew install docker/tap/sbx
sbx login
sbx policy init allow-all
```

The `allow-all` network policy is global: every local sandbox can reach every host. The sandbox proxy still sees all traffic. To change one rule, use `sbx policy allow`, `sbx policy deny` or `sbx policy rm`. `sbx policy reset --force` deletes all custom rules of all sandboxes and stops the running sandboxes. After a reset, run `sbx policy init` again.

## Build and run

A new sandbox takes the template that CI pushes to GHCR, with no build on the Mac. The image is private, so `docker` needs a login to `ghcr.io` and `sbx` needs a registry secret: see [The template of GHCR](template.md#the-template-of-ghcr). For a template of your own, `just sbx build` builds `Dockerfile.sbx` on the local `agent:latest` image and loads the result into `sbx`, and an empty `SBX_TEMPLATE` selects it. Run `just pull` or `just build` first to get a current agent image. Then fill the shared folders of the agents one time, and start Claude Code in a folder:

```bash
just sbx seed
just sbx run claude ~/Repositories/acme/example
```

The recipes use one sandbox, `coding-agent-sandbox`, for all folders and all agents, as the devcontainer is one container. For a sandbox with another name, see [Another sandbox](#another-sandbox). `just sbx run` does these steps:

1. It loads your SSH keys into the SSH agent of the Mac. See [SSH keys](connections.md#ssh-keys).
2. When the sandbox does not exist, it creates the sandbox from the template, with the kit of [Agent state](folders.md#agent-state) and the folders of [Folders](folders.md#folders).
3. It starts the agent in the sandbox, in that folder. A stopped sandbox starts first.

The agent is a command in the sandbox. `claude`, `codex`, `pi` and `omp` get the flag that skips their approval prompts. Each other command runs as it is: `freehand`, which has no approval prompts, and commands such as `gemini` or `fish`. The arguments after the folder go to the agent, for example `just sbx run claude . --continue`. Without a folder, the agent starts in the current folder.

The sandbox runs until `sbx stop coding-agent-sandbox`, also with no session in it, because the kit asks for that. A stopped sandbox keeps its state. `sbx rm coding-agent-sandbox` deletes the sandbox and keeps the files on the host.

### Sessions

`just sbx run` starts each session through [`scripts/agents/exec.sh`](../../scripts/agents/exec.sh), the script that starts the agents of the devcontainer. So a session in the sandbox has these functions:

| Function              | Behavior                                                                                                                                                                                                        |
| --------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Closed terminal       | `sbx exec` leaves the program running after a hangup. `exec.sh` stops each process of the session in the sandbox.                                                                                               |
| Sleep of the Mac      | While the agent works, `caffeinate` holds off idle sleep. See [agent-sleep.md](../guides/agent-sleep.md).                                                                                                       |
| Notifications         | The agent gets the `TERM_PROGRAM` of the host terminal, and Pi starts with its notify extension. See [agent-notifications.md](../guides/agent-notifications.md).                                                |
| Resume label in Herdr | `exec.sh` keeps the commands of `AGENT_RESUME` and `AGENT_RESUME_ID` on the terminal. [`cbx`](../guides/cbx.md#herdr) sets them, and `just sbx run` does not. See [agent-resume.md](../guides/agent-resume.md). |

### Another sandbox

`SBX_NAME` names the sandbox that `create`, `seed` and `run` use. Without it, the name is `coding-agent-sandbox`. Set it for one command, or in `.env` for each command in this repository:

```bash
SBX_NAME=example just sbx run claude ~/Repositories/acme/example
```

The first run creates the sandbox `example` with the same template, kit and folders. `build` and `keys` use no sandbox name: all sandboxes have the one template and the one SSH agent of the Mac.

Each sandbox with the kit has the same shared folders, so the sandbox `example` has the logins, settings and history of the first sandbox, and `just sbx seed` keeps the folders that have files. The sandboxes do not isolate the agent state or the mounted folders from each other. Each sandbox takes 8 GiB of memory and 10 CPUs by default, so stop the sandbox that you do not use with `sbx stop <name>`.
