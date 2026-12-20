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

These numbers are for the local template of `just sbx build`. Repeat the load after each new agent image. The old image stays in the `sbx` image store, also as a `sandbox-kit-assembled` tag after a sandbox used it, and `sbx template prune` without `--all` does not remove tagged images. To get the disk space back, list the unused images, then remove the old ones by name:

```bash
sbx template prune --all --dry-run
sbx template rm <image>
```

## The template of GHCR

The last job of the workflow `Build sandbox images`, `build-sbx`, builds `Dockerfile.sbx` on the agent image of the same run and pushes it as `ghcr.io/hyperfocus1337/coding-agent-sandbox/template`. Its `:latest` tag moves only after all seven jobs passed, so a failed run leaves the last good template in place.

A new sandbox takes that template by default, so `just pull` and `just sbx build` are not necessary. `SBX_TEMPLATE` names another image in a registry. An empty `SBX_TEMPLATE` takes the local template of `just sbx build`:

```bash
SBX_TEMPLATE= just sbx create
```

`cbx` runs from each directory, where direnv does not load `.env`. So put a `SBX_TEMPLATE` that `cbx` must see in the environment of your shell.

At each create, `create.sh` reads the digest that the tag has at that moment, with the registry login of `docker`, and `sbx` pulls that digest when it does not have it. So `cbx --recreate` gets the newest template that CI pushed. A sandbox that exists does not change. `just sbx outdated` tells whether the registry has a newer template than the one of the sandbox:

| Answer     | Meaning                                                                    |
| ---------- | -------------------------------------------------------------------------- |
| `current`  | The sandbox has the newest template.                                       |
| `outdated` | The registry has a newer template. `cbx --recreate` gets it.               |
| `local`    | The template of the sandbox is not from a registry, so there is no answer. |
| `missing`  | The sandbox does not exist.                                                |

The image is private. `sbx` pulls a private image with a registry secret, which `sbx secret set --registry ghcr.io --password-stdin` stores from a token with the scope `read:packages`. `gh auth refresh --scopes read:packages` adds that scope to the token of `gh`, and `gh auth token` prints the token. The secret is a copy of the token, so store it again when `gh` gets a new one.

`cbx --recreate` removes the sandbox before the create, and a pull of the full template took 27 minutes. So it first runs `just sbx pull-template`, which gets the template into `sbx` while the sandbox stays as it is. `sbx` pulls a template only when it creates a sandbox, so [`pull.sh`](../../scripts/sbx/setup/host/pull.sh) creates the sandbox `<name>-pull` without the kit and the folders, and removes it. With the template in `sbx`, that takes about 20 seconds. A pull that fails stops `cbx --recreate`, and the sandbox stays.

When the create fails after the remove, create the sandbox from the local template, if `just sbx build` loaded one. It stays in `sbx` until you remove it:

```bash
SBX_TEMPLATE= just sbx start
```

On 2026-12-17, `sbx` 0.56.0 failed to pull a private image of GHCR without a registry secret. On 2026-12-18, with the secret, it pulled the template of 4.99 GB compressed by its digest and created a sandbox with the `shell` agent, without the kit and the folders, in 27 minutes. `sbx` keeps the pulled template, so only a new digest needs a new pull. On 2026-12-19, `cbx --recreate` created the sandbox from the same template with the `agent-state` kit and 24 folders.

## Limits

| Topic                 | Behavior                                                                                                                                                                                        |
| --------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Agent login and state | The shared folders of [Agent state](folders.md#agent-state) start empty. Fill them with `just sbx seed`, or log in to each agent in the sandbox.                                                |
| Folders               | The sandbox gets its folders when `sbx` creates it. A new mount in the mount list needs a new sandbox. See [Folders](folders.md#folders).                                                       |
| Devcontainer recipes  | The recipes of the coding-agent-container repository use `docker`. They do not see the sandbox: use `just sbx <recipe>` here.                                                                   |
| Compose features      | Watchtower and the sudo password of `entrypoint.sh` do not apply. A new agent image needs a new template and a new sandbox: `just sbx build`, or [the template of GHCR](#the-template-of-ghcr). |
| Memory                | A sandbox that runs keeps its memory, 8 GiB by default, until `sbx stop`.                                                                                                                       |
