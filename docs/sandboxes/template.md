# The template

This page describes what `Dockerfile.sbx` adds to the agent image for `sbx`, the measured cost of the sandbox on the Mac, and the limits of the sandbox.

## What the adapter changes

`sbx` needs a user `agent` with UID 1000, a real `/home/agent` directory, passwordless sudo, and the proxy variables kept across sudo. The agent image has the user and the home, so `Dockerfile.sbx` adds these parts:

- It gives `agent` passwordless sudo. The devcontainer asks for a password in its place. In `sbx`, the microVM is the isolation boundary.
- It keeps the proxy variables across sudo, because root commands such as `sudo apt-get install` go through the sandbox proxy.
- It installs Docker Engine in a layer of 206 MB, puts `agent` in the group `docker`, and sets the label that starts the engine. See [Docker](connections.md#docker).

The agent image links `/home/user` to `/home/agent`, for paths from before the user got the name `agent`. `sbx` accepts this link. It refuses to start only when `/home/agent` is the symlink.

## Measured cost

Measured on 2026-12-12 with `sbx` 0.56.0, on a Mac with 10 CPUs:

| Step                                    | Cost                                                                                       |
| --------------------------------------- | ------------------------------------------------------------------------------------------ |
| Build of `Dockerfile.sbx`               | 9 s, one layer of 116 bytes                                                                |
| `sbx template load` of the 17 GB image  | 4 min 32 s                                                                                 |
| Disk that `sbx` uses for the template   | 16 GB after the load and 30 GB after the first sandbox, in addition to the image in Docker |
| First `sbx create` from the template    | 4 min 43 s, with the `shell` agent                                                         |
| `just sbx create` with 23 folders       | 71 s                                                                                       |
| Each later `sbx create` with that agent | 18 s                                                                                       |
| Sandbox resources                       | 10 CPUs and 8 GiB of memory, by default                                                    |

On 2026-12-13, with Docker Engine in the template, the build took 38 s and the load took 4 min 11 s.

Repeat the load after each new agent image. The old image stays in the `sbx` image store, also as a `sandbox-kit-assembled` tag after a sandbox used it, and `sbx template prune` without `--all` does not remove tagged images. To get the disk space back, list the unused images, then remove the old ones by name:

```bash
sbx template prune --all --dry-run
sbx template rm <image>
```

## Limits

| Topic                 | Behavior                                                                                                                                         |
| --------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------ |
| Agent login and state | The shared folders of [Agent state](folders.md#agent-state) start empty. Fill them with `just sbx seed`, or log in to each agent in the sandbox. |
| Folders               | The sandbox gets its folders when `sbx` creates it. A new mount in the mount list needs a new sandbox. See [Folders](folders.md#folders).        |
| Devcontainer recipes  | The recipes of the coding-agent-container repository use `docker`. They do not see the sandbox: use `just sbx <recipe>` here.                    |
| Compose features      | Watchtower and the sudo password of `entrypoint.sh` do not apply. A new agent image needs `just sbx build` and a new sandbox.                    |
| Memory                | A sandbox that runs keeps its memory, 8 GiB by default, until `sbx stop`.                                                                        |
