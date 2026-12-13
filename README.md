# Coding agent sandbox

A secure, containerized sandbox for running coding agents (Claude Code, Codex, Gemini, and others). It is a [Dev Container](https://containers.dev/) that runs agents against a pinned, reproducible toolchain isolated from the host rather than directly on your machine. The container runs as an unprivileged non-root user `agent`, and every tool and language version is pinned in [`mise.toml`](mise.toml).

## Quick start

Prerequisites: Docker (Docker Desktop or OrbStack) and [`just`](https://github.com/casey/just). Optionally VS Code or Cursor with the Dev Containers extension.

1. **Get the image.** Pull the prebuilt images from GHCR, or build them locally:

   ```bash
   just pull      # pull prebuilt images from GHCR
   # or
   just build     # build all five layers locally
   ```

2. **Start the container:**

   ```bash
   just up
   ```

3. **Install the agent extensions** (Claude plugins, skills, MCP servers) once the container is running:

   ```bash
   just install-extensions
   ```

4. **Get a shell inside**, then run an agent in one of your project directories:

   ```bash
   just cd                    # fish shell in the container, in /workspaces
   just claude my-project     # cd into my-project and start Claude Code
   ```

Alternatively, open the repo in VS Code or Cursor and choose **Reopen in Container** to use it as an editor dev container.

## Everyday commands

Run `just` with no arguments to list every recipe. The common ones:

| Command                        | What it does                                                     |
| ------------------------------ | ---------------------------------------------------------------- |
| `just up`                      | Start the devcontainer (compose stack)                           |
| `just stop` / `just rm`        | Stop / remove the container                                      |
| `just restart`                 | Bring the container back on the current compose config           |
| `just recreate`                | Delete the container and start a fresh one                       |
| `just projects`                | List the projects (repos in group mounts, and project mounts)    |
| `just projects-table`          | Show the mounts as a table: kind, state, repos, host directory   |
| `just projects-grouped`        | Show each mount as a heading, with its projects below it         |
| `just cd my-project`           | Open a fish shell in a project directory (bare: /workspaces)     |
| `just claude my-project`       | Start Claude Code inside a project directory                     |
| `just sessions`                | List the Claude sessions running in the container                |
| `just resume my-project`       | Continue that project's most recent Claude session               |
| `just resume-session <id>`     | Resume one exact session by id, as `just sessions` prints it     |
| `just codex my-project`        | Start Codex inside a project directory                           |
| `just codex-resume my-project` | Continue that project's most recent Codex session                |
| `just transcript <pattern>`    | Copy a session to /tmp/copied-sessions on the other side         |
| `just stats` / `just ps`       | Show the container's load / its processes as a tree              |
| `just agent-usage`             | Live CPU and memory of the agents, the container, and the VM     |
| `just agent-sessions`          | Live list of agent sessions: name, status, CPU, memory, title    |
| `just top`                     | Open htop in the container                                       |
| `just install-extensions`      | Install Claude plugins/skills/MCP servers (run once, after `up`) |
| `just update`                  | Bump the mise.toml pins and update the agents                    |
| `just build`                   | Build all five image layers locally                              |
| `just pull`                    | Pull the prebuilt images from GHCR                               |
| `just watchtower-update`       | One-shot Watchtower pull + recreate now                          |

`stop`, `rm`, `restart`, `recreate` and `up` list the agent sessions running in the container and ask before they kill them. They ask nothing when no session runs, and `up` asks only when compose will recreate the container.

## What's inside

The devcontainer is built from a layered stack of images (`base` → `node` → `tooling` → `python` → `agent`); the top `devcontainer-agent` image is the one that runs and ships the agent CLIs plus the developer tooling they shell out to.

- [Image layers](docs/tooling/images.md): what each of the five Dockerfiles adds.
- [apt packages](docs/tooling/apt-packages.md): the OS packages installed in the base and tooling layers.

### Configuration and scripts

| Path                 | Description                                                                                                           |
| -------------------- | --------------------------------------------------------------------------------------------------------------------- |
| `.devcontainer/`     | VS Code / Cursor Dev Container configuration (optional; this repo often gitignores this tree locally).                |
| `config/config.fish` | Fish shell configuration (mise activation, Starship prompt, direnv hook, PATH).                                       |
| `config/update.fish` | Fish `update` function: updates the pnpm and uv tools and the agent resources, and bumps the `mise.toml` pins.        |
| `config/herdr-core/` | Settings of herdr-core (`hc`) in the container: new terminals of a host Herdr start fish.                             |
| `config/machine-id`  | Fixed `/etc/machine-id` of the container, so herdr-core keeps its identity through an image update.                   |
| `host/`              | The `cas` fish function and its completions, for the host shell. See [host/README.md](host/README.md).                |
| `scripts/`           | The scripts behind the recipes and the image build, one folder per topic. See [scripts/README.md](scripts/README.md). |
| `Justfile`           | Convenience commands for building the images and common container tasks.                                              |

## Documentation

How-to and reference guides for building, configuring, and running the sandbox.

| Doc                                                                | Covers                                                                                                          |
| ------------------------------------------------------------------ | --------------------------------------------------------------------------------------------------------------- |
| [cas.md](docs/guides/cas.md)                                       | The `cas` fish function: install it, its commands, and what it asks before it stops agent sessions              |
| [building-images.md](docs/guides/building-images.md)               | Building the image layers: single-layer builds, `BASE_IMAGE`, CI, runtime personal state, overridable variables |
| [version-management.md](docs/guides/version-management.md)         | How languages and pinned tools are installed and versioned via mise                                             |
| [timezone.md](docs/guides/timezone.md)                             | Setting the container timezone via the `TZ` build variable (default `Europe/Amsterdam`, UTC+2)                  |
| [sudo-password.md](docs/guides/sudo-password.md)                   | Enabling `sudo` for ad-hoc package installs by setting a password at runtime                                    |
| [watchtower.md](docs/guides/watchtower.md)                         | Auto-updating containers from GHCR with Watchtower                                                              |
| [docker.md](docs/guides/docker.md)                                 | Running Docker in the sandbox through the privileged `docker:dind` sidecar, and its limits                      |
| [docker-sandboxes.md](docs/guides/docker-sandboxes.md)             | Experiment: running the agent image as a Docker Sandboxes (`sbx`) template, and what it costs                   |
| [sharing-claude-history.md](docs/guides/sharing-claude-history.md) | Migrating Claude Code conversation history across machines or Docker volumes                                    |
| [nvim.md](docs/guides/nvim.md)                                     | Minimal Neovim setup for editing in-container, with yank landing on the host clipboard                          |
| [agent-notifications.md](docs/guides/agent-notifications.md)       | Desktop notifications from Claude and Pi in the container                                                       |
| [herdr.md](docs/guides/herdr.md)                                   | The container as a Herdr machine, what it can reach on the host, and agent status in Herdr                      |
| [agent-resume.md](docs/guides/agent-resume.md)                     | The resume command that `exec.sh` keeps in a Herdr tab label, and when it stays                                 |
| [agent-sleep.md](docs/guides/agent-sleep.md)                       | How `exec.sh` keeps the Mac awake while an agent works                                                          |

## Lessons learned (while building this project)

Investigation notes and writeups from building the sandbox: approaches that were tried, why they did or did not work, and what the current setup settled on.

| Doc                                                                               | Covers                                                                                           |
| --------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------ |
| [fish-history-docker-mounts.md](docs/lessons/fish-history-docker-mounts.md)       | Why fish history breaks across Docker mount boundaries (cross-device `rename()`) and the fix     |
| [sharing-claude-config-lessons.md](docs/lessons/sharing-claude-config-lessons.md) | What went wrong bind-mounting the host `~/.claude` into the devcontainer, and what to do instead |

## Research (options weighed before deciding)

Investigations into tools or base images that were considered and measured, with the numbers behind the decision. Kept so the same question is not researched twice.

| Doc                                                                  | Covers                                                                                          |
| -------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------- |
| [base-image-git-version.md](docs/research/base-image-git-version.md) | Which base image ships a git 2.48+, and why `debian:trixie-slim` plus a source build still wins |
| [brew-research.md](docs/research/brew-research.md)                   | Whether Homebrew on Linux could replace the apt/mise package installs, and why it was rejected  |
