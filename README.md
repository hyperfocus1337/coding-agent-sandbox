# Coding agent sandbox

A secure, containerized sandbox for running coding agents (Claude Code, Codex, Gemini, and others). It is a [Dev Container](https://containers.dev/) that runs agents against a pinned, reproducible toolchain isolated from the host rather than directly on your machine. The container runs as an unprivileged non-root user `agent`, and every tool and language version is pinned in [`mise.toml`](mise.toml).

## Quick start

Prerequisites: Docker (Docker Desktop or OrbStack) and [`just`](https://github.com/casey/just). The `cas` command also needs fish, fzf and fd. Optionally VS Code or Cursor with the Dev Containers extension.

1. **Get the image.** Pull the prebuilt images from GHCR, or build them locally:

   ```bash
   just pull      # pull prebuilt images from GHCR
   # or
   just build     # build all five layers locally
   ```

2. **Install `cas`**, the fish command for the container. It expects this repository at `~/Repositories/agents/coding-agent-sandbox`:

   ```bash
   ln -s ~/Repositories/agents/coding-agent-sandbox/host/fish/functions/cas.fish ~/.config/fish/functions/cas.fish
   ln -s ~/Repositories/agents/coding-agent-sandbox/host/fish/completions/cas.fish ~/.config/fish/completions/cas.fish
   ```

3. **Start the container:**

   ```bash
   cas --start
   ```

4. **Install the agent extensions** (Claude plugins, skills, MCP servers) once the container is running:

   ```bash
   just install-extensions
   ```

5. **Mount a project**, then run an agent in it or get a shell inside:

   ```bash
   cas add ~/Repositories/acme   # mount every repo of the org acme, then restart to apply
   cas claude my-project         # start Claude Code in my-project
   cas claude                    # pick the project with fzf
   cas cd                        # fish shell in the container, in /workspaces
   ```

Without fish, use the recipe of each command: `just up`, `just add-project`, `just claude my-project`, `just cd`. Alternatively, open the repo in VS Code or Cursor and choose **Reopen in Container** to use it as an editor dev container.

## Everyday commands

`cas` runs from any directory, picks a project with fzf when you name none, and has completions. `cas -h` lists its commands, and [cas.md](docs/guides/cas.md) describes them. Each command runs a recipe of the `Justfile`, which you can also run directly from the repository root.

### Agents

Name the project by its repo, by `org/repo` or by `.` inside it. With no project, `cas` opens an fzf pick.

| Command                        | Recipe                         | What it does                                                 |
| ------------------------------ | ------------------------------ | ------------------------------------------------------------ |
| `cas claude my-project`        | `just claude my-project`       | Start Claude Code inside a project directory                 |
| `cas codex my-project`         | `just codex my-project`        | Start Codex inside a project directory                       |
| `cas pi my-project`            | `just pi my-project`           | Start Pi inside a project directory                          |
| `cas omp my-project`           | `just omp my-project`          | Start Oh My Pi inside a project directory                    |
| `cas resume claude my-project` | `just resume my-project`       | Continue that project's most recent Claude session           |
| `cas resume codex my-project`  | `just codex-resume my-project` | Continue that project's most recent Codex session            |
| `cas resume claude <id>`       | `just resume-session <id>`     | Resume one exact session by id, as `just sessions` prints it |
| `cas transcript <pattern>`     | `just transcript <pattern>`    | Copy a session to /tmp/copied-sessions on the other side     |

### Projects

A project is a repo in a mounted org dir, or a dir that is mounted on its own. See [Mounting host projects](docs/guides/mounting-projects.md).

| Command                          | Recipe                                    | What it does                                                   |
| -------------------------------- | ----------------------------------------- | -------------------------------------------------------------- |
| `cas projects`                   | `just projects`                           | List the projects (repos in group mounts, and project mounts)  |
| `cas projects --table`           | `just projects-table`                     | Show the mounts as a table: kind, state, repos, host directory |
| `cas projects --group`           | `just projects-grouped`                   | Show each mount as a heading, with its projects below it       |
| `cas add acme`                   | `just add-project acme`                   | Mount the org dir `~/Repositories/acme` as a group             |
| `cas rename my-project new-name` | `just rename-project my-project new-name` | Rename a repo, or a mount, on the host and in `/workspaces`    |
| `cas cd my-project`              | `just cd my-project`                      | Open a fish shell in a project directory (bare: /workspaces)   |

### Monitoring

Each view is live until you press Ctrl-C, except `--ps`, which prints one time.

| Command              | Recipe                | What it does                                                  |
| -------------------- | --------------------- | ------------------------------------------------------------- |
| `cas top`            | `just agent-usage`    | Live CPU and memory of the agents, the container, and the VM  |
| `cas top --sessions` | `just agent-sessions` | Live list of agent sessions: name, status, CPU, memory, title |
| `cas top --htop`     | `just top`            | Open htop in the container                                    |
| `cas top --stats`    | `just stats`          | Show the container's load                                     |
| `cas top --ps`       | `just ps`             | Show the container's processes as a tree                      |

### Container

You seldom need `cas --start`: a command that needs the container asks to start a stopped one.

| Command          | Recipe          | What it does                                           |
| ---------------- | --------------- | ------------------------------------------------------ |
| `cas --start`    | `just up`       | Start the devcontainer (compose stack)                 |
| `cas --stop`     | `just stop`     | Stop the container                                     |
| `cas --restart`  | `just restart`  | Bring the container back on the current compose config |
| `cas --recreate` | `just recreate` | Delete the container and start a fresh one             |

`stop`, `rm`, `restart`, `recreate` and `up` list the agent sessions running in the container and ask before they kill them. They ask nothing when no session runs, and `up` asks only when compose will recreate the container. The `cas` commands for them ask the same question once.

### Recipes without a `cas` command

Run `just` with no arguments to list every recipe. The common ones:

| Recipe                    | What it does                                                     |
| ------------------------- | ---------------------------------------------------------------- |
| `just sessions`           | List the Claude sessions running in the container                |
| `just rm`                 | Remove the container                                             |
| `just install-extensions` | Install Claude plugins/skills/MCP servers (run once, after `up`) |
| `just update`             | Bump the mise.toml pins and update the agents                    |
| `just build`              | Build all five image layers locally                              |
| `just pull`               | Pull the prebuilt images from GHCR                               |
| `just watchtower-update`  | One-shot Watchtower pull + recreate now                          |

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
| [cbx.md](docs/guides/cbx.md)                                       | The `cbx` fish function: the commands of `cas` for the sandbox of Docker Sandboxes                              |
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
