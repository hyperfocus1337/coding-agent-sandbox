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

`sbx` mounts the project at its host path. Add more projects as more arguments, with `:ro` for read-only. A stopped sandbox keeps its state. `sbx rm <name>` deletes the sandbox and keeps the project files on the host.

## What the adapter changes

`sbx` needs a user `agent` with UID 1000, a real `/home/agent` directory, passwordless sudo, and the proxy variables kept across sudo. `Dockerfile.sbx` adds one layer that does this:

- It renames `user` to `agent`. The UID stays 1000.
- It moves the home to `/home/agent` and links `/home/user` to it, so the `/home/user` paths in the image ENV still work. `sbx` refuses to start when `/home/agent` is the symlink.
- It leaves `~/.cache` (3.5 GB of download caches) out of the move.
- It gives `agent` passwordless sudo. This removes the guard of [sudo-password.md](sudo-password.md). In `sbx`, the microVM is the isolation boundary.

## Measured cost

Measured on 2026-12-11 with `sbx` 0.56.0, on a Mac with 10 CPUs:

| Step                                   | Cost                                      |
| -------------------------------------- | ----------------------------------------- |
| Build of `Dockerfile.sbx`              | 16 s, one layer of 1.36 GB                |
| `sbx template load` of the 17 GB image | 5 min                                     |
| Disk that `sbx` uses for the template  | 32 GB, in addition to the image in Docker |
| First `sbx create` from the template   | 26 s                                      |
| Sandbox resources                      | 10 CPUs and 8 GiB of memory, by default   |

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
