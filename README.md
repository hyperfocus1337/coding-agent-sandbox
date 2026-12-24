# Coding agent sandbox

A sandbox for coding agents (Claude Code, Codex, Pi, Oh My Pi, and others). The agents run in a microVM of [Docker Sandboxes](https://docs.docker.com/ai/sandboxes/) (`sbx`), on an image with a pinned toolchain. The agents run as the user `agent`, who is not root, and [`mise.toml`](mise.toml) pins each tool and language version.

This repository has the image and the sandbox. The devcontainer that runs the same image with docker compose, and its `cas` command, are in the coding-agent-container repository.

## Quick start

Prerequisites: macOS on Apple silicon, Docker (Docker Desktop or OrbStack) for the image, `sbx`, and [`just`](https://github.com/casey/just). The `cbx` command also needs fish, fzf and fd. [docs/sandboxes](docs/sandboxes/README.md#setup) has the setup of `sbx`.

1. **Get access to the template.** A new sandbox takes the template that CI pushes to GHCR. The image is private, so `docker` needs a login to `ghcr.io` and `sbx` needs a registry secret: see [The template of GHCR](docs/sandboxes/template.md#the-template-of-ghcr). To build the template on the Mac in its place, run these commands and set `SBX_TEMPLATE` to an empty value:

   ```bash
   just pull        # pull the prebuilt images from GHCR
   # or
   just build       # build all six layers locally
   just sbx build   # build the template and load it into Docker Sandboxes
   ```

2. **Install `cbx`**, the fish command for the sandbox. It expects this repository at `~/Repositories/agents/coding-agent-sandbox`:

   ```bash
   ln -s ~/Repositories/agents/coding-agent-sandbox/host/fish/functions/cbx.fish ~/.config/fish/functions/cbx.fish
   ln -s ~/Repositories/agents/coding-agent-sandbox/host/fish/completions/cbx.fish ~/.config/fish/completions/cbx.fish
   ```

3. **Mount a project**, then run an agent in it or get a shell:

   ```bash
   cbx add ~/Repositories/acme   # mount every repo of the org acme
   cbx claude my-project         # start Claude Code in my-project
   cbx claude                    # pick the project with fzf
   cbx cd                        # fish shell in the sandbox, in the current folder
   ```

The first command that needs the sandbox creates and starts it. Without fish, use the recipes: `just add-project`, `just sbx run claude <folder>`, `just sbx run fish`.

## Everyday commands

`cbx` runs from any directory, picks a project with fzf when you name none, and has completions. `cbx -h` lists its commands, and [cbx.md](docs/guides/cbx.md) describes them. Each command runs a recipe of [`sbx/mod.just`](sbx/mod.just), which `just sbx` lists.

| Command                        | What it does                                                           |
| ------------------------------ | ---------------------------------------------------------------------- |
| `cbx claude my-project`        | Start Claude Code in a project (also `codex`, `pi`, `omp`, `freehand`) |
| `cbx resume claude my-project` | Continue the newest session of that project                            |
| `cbx projects`                 | List the projects (`--table` and `--group` show the mounts)            |
| `cbx add acme`                 | Mount the org dir `~/Repositories/acme` as a group                     |
| `cbx rename my-project name`   | Rename a repo, or a mount                                              |
| `cbx cd my-project`            | Open a fish shell in a project                                         |
| `cbx top`                      | Show the CPU and memory of the agents, live                            |
| `cbx transcript <pattern>`     | Copy a session to the other side, the Mac or the sandbox               |
| `cbx --start`, `cbx --stop`    | Start and stop the sandbox                                             |

Recipes for work that `cbx` does not do:

| Recipe                        | What it does                                          |
| ----------------------------- | ----------------------------------------------------- |
| `just sbx seed`               | Fill the shared folders of the sandbox from `config/` |
| `just sbx install-extensions` | Install the Claude plugins, skills and MCP servers    |
| `just sbx backup`             | Back up the shared folders of the sandbox             |
| `just update`                 | Bump the `mise.toml` pins and update the agents       |
| `just build`                  | Build all six image layers locally                    |
| `just pull`                   | Pull the prebuilt images from GHCR                    |

## What's inside

The image is a stack of six layers (`base` → `node` → `tooling` → `python` → `extras` → `agent`). The top `agent` image has the agent CLIs and the developer tooling that they use. [`Dockerfile.sbx`](Dockerfile.sbx) adds one layer to it for the template of the sandbox. The cloud template skips `extras`, see [Cloud sandboxes](docs/sandboxes/cloud.md#size-limit-of-the-image).

- [Image layers](docs/tooling/images.md): what each of the six Dockerfiles adds.
- [apt packages](docs/tooling/apt-packages.md): the OS packages of the base and tooling layers.
- [Install notes](docs/tooling/install-notes.md): the reasons behind the install steps of the Dockerfiles.

| Path                 | Description                                                                                                    |
| -------------------- | -------------------------------------------------------------------------------------------------------------- |
| `config/config.fish` | Fish shell configuration of the image (mise activation, Starship prompt, direnv hook, PATH).                   |
| `config/update.fish` | Fish `update` function: updates the pnpm and uv tools and the agent resources, and bumps the `mise.toml` pins. |
| `config/herdr-core/` | Settings of herdr-core (`hc`), which `just sbx seed` copies into the sandbox.                                  |
| `host/`              | The `cbx` fish function and its completions, for the host shell. See [host/README.md](host/README.md).         |
| `sbx/`               | The recipes, the kit and the mount list of the sandbox. See [sbx/README.md](sbx/README.md).                    |
| `scripts/`           | The scripts behind the recipes and the image build. See [scripts/README.md](scripts/README.md).                |
| `Justfile`           | The recipes for the image builds, the tool versions and the mount list.                                        |

## Documentation

| Doc                                                          | Covers                                                                      |
| ------------------------------------------------------------ | --------------------------------------------------------------------------- |
| [docs/sandboxes](docs/sandboxes/README.md)                   | The sandbox: setup, recipes, folders, agent state, SSH keys, Docker, Herdr  |
| [cbx.md](docs/guides/cbx.md)                                 | The `cbx` fish function: install it, its commands, and the mounts           |
| [building-images.md](docs/guides/building-images.md)         | Building the image layers: single-layer builds, `BASE_IMAGE`, CI, variables |
| [version-management.md](docs/guides/version-management.md)   | How languages and pinned tools are installed and versioned with mise        |
| [timezone.md](docs/guides/timezone.md)                       | The timezone of the image, from the `TZ` build variable                     |
| [nvim.md](docs/guides/nvim.md)                               | The Neovim setup of the image, with yank to the host clipboard              |
| [agent-notifications.md](docs/guides/agent-notifications.md) | Desktop notifications from Claude and Pi                                    |
| [agent-resume.md](docs/guides/agent-resume.md)               | The resume command that `exec.sh` keeps in a Herdr tab label                |
| [agent-sleep.md](docs/guides/agent-sleep.md)                 | How `exec.sh` keeps the Mac awake while an agent works                      |

## Research

Investigations with the numbers behind a decision, kept so that the same question is not researched two times.

| Doc                                                                                            | Covers                                                                 |
| ---------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------- |
| [devcontainer-vs-sandbox-performance.md](docs/research/devcontainer-vs-sandbox-performance.md) | What the devcontainer and the sandbox cost on the Mac                  |
| [base-image-git-version.md](docs/research/base-image-git-version.md)                           | Which base image has git 2.48 or newer, and why the source build stays |
| [brew-research.md](docs/research/brew-research.md)                                             | Why Homebrew on Linux does not replace the apt and mise installs       |
