# Docker Sandboxes experiment

[Docker Sandboxes](https://docs.docker.com/ai/sandboxes/) (the `sbx` CLI) runs an agent in a microVM. This repo can run its `devcontainer-agent` image as an `sbx` template, next to the compose devcontainer. This is an experiment: the compose setup does not change and does not use the template.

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

`just build-sbx` builds `Dockerfile.sbx` on the local `devcontainer-agent:latest` image and loads the result into `sbx`. Run `just pull` or `just build` first to get a current agent image. Then start Claude Code in a sandbox on a project:

```bash
sbx run --pull never -t coding-agent-sandbox/devcontainer-sbx:local claude ~/Repositories/acme/example
```

`sbx` mounts the project at its host path, and the agent starts there. A stopped sandbox keeps its state. `sbx rm <name>` deletes the sandbox and keeps the project files on the host.

### More folders

A sandbox can mount more than one folder. The first path is the project. Add each other folder as one more argument:

```bash
sbx run --pull never -t coding-agent-sandbox/devcontainer-sbx:local claude \
  ~/Repositories/acme/example ~/Repositories/acme/docs:ro ~/Repositories/acme/data:/workspace/data
```

| Argument         | Mount in the sandbox            |
| ---------------- | ------------------------------- |
| `PATH`           | At the host path, writable      |
| `PATH:ro`        | At the host path, read-only     |
| `PATH:TARGET`    | At the path `TARGET`, writable  |
| `PATH:TARGET:ro` | At the path `TARGET`, read-only |

`TARGET` is an absolute path in the sandbox, and each folder needs its own. The project does not accept a `TARGET`. Without a path argument, the sandbox mounts no host folder and the agent works in the filesystem of the sandbox.

## What the adapter changes

`sbx` needs a user `agent` with UID 1000, a real `/home/agent` directory, passwordless sudo, and the proxy variables kept across sudo. The agent image has the user and the home, so `Dockerfile.sbx` adds one layer of 116 bytes with the sudo rule:

- It gives `agent` passwordless sudo. This removes the guard of [sudo-password.md](sudo-password.md). In `sbx`, the microVM is the isolation boundary.
- It keeps the proxy variables across sudo, because root commands such as `sudo apt-get install` go through the sandbox proxy.

The agent image links `/home/user` to `/home/agent`, for paths from before the user got the name `agent`. `sbx` accepts this link. It refuses to start only when `/home/agent` is the symlink.

## Measured cost

Measured on 2026-12-11 with `sbx` 0.56.0, on a Mac with 10 CPUs:

| Step                                   | Cost                                      |
| -------------------------------------- | ----------------------------------------- |
| Build of `Dockerfile.sbx`              | 9 s, one layer of 116 bytes               |
| `sbx template load` of the 17 GB image | 5 min                                     |
| Disk that `sbx` uses for the template  | 32 GB, in addition to the image in Docker |
| First `sbx create` from the template   | 26 s                                      |
| Sandbox resources                      | 10 CPUs and 8 GiB of memory, by default   |

The load, disk and create values are from the adapter before the user got the name `agent`. That adapter had one more layer of 1.36 GB.

Repeat the load after each new agent image. The old image stays in the `sbx` image store, also as a `sandbox-kit-assembled` tag after a sandbox used it, and `sbx template prune` without `--all` does not remove tagged images. To get the disk space back, list the unused images, then remove the old ones by name:

```bash
sbx template prune --all --dry-run
sbx template rm <image>
```

## Limits

| Topic                 | Behavior                                                                                                                                                                                                                                                            |
| --------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Docker in the sandbox | No Docker daemon. The template is not based on a `-docker` image of `sbx`, and the `docker:dind` sidecar of compose is not there.                                                                                                                                   |
| Agent login and state | The named volumes of compose are not there, so the agent settings and history start empty. An agent with a credential in the `sbx` secret store (`sbx secret ls`) needs no login, because the proxy adds the credential. Log in to the other agents in the sandbox. |
| Compose features      | Published ports, herdr-core, Watchtower and the `entrypoint.sh` steps do not apply.                                                                                                                                                                                 |
