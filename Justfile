# ──────────────────────────────────────────────────────────────────────────────
# Variables (shared across sections)
# ──────────────────────────────────────────────────────────────────────────────

# Running devcontainer container name. Used by Container lifecycle, Shell access,
# Agent sessions, Setup and Projects.
CONTAINER := "coding-agent-sandbox-devcontainer"

# The docker:dind sidecar that runs the Docker daemon for the sandbox. Used by Container
# lifecycle, so that stop and rm do not leave inner containers running.
DOCKER_SIDECAR := "coding-agent-sandbox-docker"

# This repo inside the container: in the agents group mount, where
# .devcontainer/docker-compose.yml also mounts it. Used by Agent sessions and Setup.
SANDBOX_DIR := "/workspaces/groups/agents/coding-agent-sandbox"

# Both compose files, in override-last order. Used by Container lifecycle and Watchtower.
# The override is also read and written by scripts/projects/lib.sh, which has the path.
COMPOSE_FILES := "-f .devcontainer/docker-compose.yml -f .devcontainer/docker-compose.override.yml"

# Five-layer image chain: base -> node -> tooling -> python -> agent.
# Each is published independently in CI. Used by both Registry (pull) and Image builds.
IMAGE_BASE := "ghcr.io/hyperfocus1337/coding-agent-sandbox/devcontainer-base"
# Adds Node + all npm-global packages (JS dev tools + npm-based AI CLIs) on top of base.
IMAGE_NODE := "ghcr.io/hyperfocus1337/coding-agent-sandbox/devcontainer-node"
# Adds general (non-node) developer tooling (gh, glab, tofu, cloud CLIs, git-delta, just, just-lsp, chezmoi) on top of node.
IMAGE_TOOLING := "ghcr.io/hyperfocus1337/coding-agent-sandbox/devcontainer-tooling"
# Adds Python + uv and the Playwright browser stack (Chromium + system deps) on top of tooling.
IMAGE_PYTHON := "ghcr.io/hyperfocus1337/coding-agent-sandbox/devcontainer-python"
# Adds script-based AI agent installers + agent config (Claude Code, Tessl, apm) on top of python. This is the image the devcontainer runs.
IMAGE_AGENT := "ghcr.io/hyperfocus1337/coding-agent-sandbox/devcontainer-agent"
# Experiment: the agent image with the Docker Sandboxes (sbx) adapter of Dockerfile.sbx. Local
# only, not published. See docs/guides/docker-sandboxes.md.
IMAGE_SBX := "coding-agent-sandbox/devcontainer-sbx:local"

# ──────────────────────────────────────────────────────────────────────────────
# Default
# ──────────────────────────────────────────────────────────────────────────────

# --unsorted keeps recipes in source order, which is why the sections below run
# daily use first (lifecycle, access, sessions) and one-off or rare work last
# (setup, builds, mise, registry, maintenance, watchtower).
# List all available recipes (default when running `just` with no arguments).
default:
    @just --list --unsorted

# ──────────────────────────────────────────────────────────────────────────────
# Container lifecycle
# ──────────────────────────────────────────────────────────────────────────────

# Each recipe that can kill the container runs confirm-kill.sh first, which lists the
# agent sessions in it and asks. It stays silent when nothing runs, and `up` asks only
# when compose will recreate. SANDBOX_CONFIRMED=1 skips it, for a caller that asked.

# Start using docker compose by default.
[group('lifecycle')]
up: up-compose

# Mounts are baked into a container when it is created, so `restart-compose` below
# never applies a mount that was added since. This converges compose first, which
# recreates the container when its config changed, and bounces it only when compose
# left it alone. A stopped container is started.
# Restart the devcontainer so it comes back with the current compose config.
[group('lifecycle')]
restart: fix-name
    @bash scripts/container/confirm-kill.sh {{ CONTAINER }} && SANDBOX_CONFIRMED=1 bash scripts/container/restart.sh {{ CONTAINER }}

# `restart` above is enough when the compose config changed. This is the way to recycle
# a container whose config did not, so compose would leave it alone.
# Delete the container and start a fresh one, even when the compose config is unchanged.
[group('lifecycle')]
recreate: fix-name
    @bash scripts/container/confirm-kill.sh {{ CONTAINER }}
    @docker rm -f {{ CONTAINER }} 2>/dev/null || true
    @just up

# Stop the devcontainer.
[group('lifecycle')]
stop: fix-name
    @bash scripts/container/confirm-kill.sh {{ CONTAINER }}
    docker stop {{ CONTAINER }}
    @docker stop {{ DOCKER_SIDECAR }} >/dev/null 2>&1 || true

# The sidecar goes too, but its data volume stays.
# Remove the devcontainer (stop and delete).
[group('lifecycle')]
rm: fix-name
    @bash scripts/container/confirm-kill.sh {{ CONTAINER }}
    docker stop {{ CONTAINER }}
    docker rm {{ CONTAINER }}
    @docker rm -f {{ DOCKER_SIDECAR }} >/dev/null 2>&1 || true

# --- Backends behind up/restart ---

# A recreate is create <old-id>_<name>, stop and remove the old container, rename. A Ctrl-C
# during it stops compose before the rename, and compose up to 5.8.1 never renames later:
# the next `up` removes the old container if it is still there, and starts the new one
# under the temporary name. Every recipe that finds it by CONTAINER then misses it. Each
# lifecycle recipe runs this first, and `up-compose` again after compose, for the case
# where the old container was still there. Costs one docker inspect when nothing is wrong.
# Give a container that compose left under its temporary name its name back.
[private]
fix-name:
    @docker inspect {{ CONTAINER }} >/dev/null 2>&1 || { id="$(docker ps -aq --filter 'name=^/[0-9a-f]{12}_{{ CONTAINER }}$' | head -n1)"; [ -z "$id" ] || docker rename "$id" {{ CONTAINER }}; }

# Start the devcontainer with docker compose (what `up` calls).
[group('lifecycle')]
up-compose: fix-name init-volumes
    @bash scripts/container/confirm-kill.sh {{ CONTAINER }} {{ COMPOSE_FILES }}
    docker compose {{ COMPOSE_FILES }} up -d
    @just fix-name

# Reuses the existing container, so it cannot apply a new mount. Use `restart` above
# unless that is what you want.
# Restart the devcontainer with raw `docker compose restart` (no recreate).
[group('lifecycle')]
restart-compose:
    @bash scripts/container/confirm-kill.sh {{ CONTAINER }}
    docker compose {{ COMPOSE_FILES }} restart

# cas runs `confirm-kill --list` to name the pi, Codex and Oh My Pi sessions next to its
# own Claude list, before it asks and passes SANDBOX_CONFIRMED=1 to a recipe.
[private]
[no-exit-message]
confirm-kill *ARGS:
    @bash scripts/container/confirm-kill.sh {{ CONTAINER }} {{ ARGS }}

# Start the devcontainer with the devcontainer CLI instead of compose.
[group('lifecycle')]
up-dev:
    devcontainer up

# ──────────────────────────────────────────────────────────────────────────────
# Shell access
# ──────────────────────────────────────────────────────────────────────────────

# -u agent: the container runs `user: root` so entrypoint.sh can seed the sudo
# password, but exec sessions must land as agent (docker exec defaults to root).
#
# -e COLORTERM copies the host value (truecolor in Ghostty and Herdr). Without it the
# container has TERM=xterm and 8 colors, so a Claude started here maps its theme to ANSI
# colors and paints panes and message rows in the terminal's gray.
#
# -w takes the directory, so this needs no `cd` inside the shell, and the argument can
# be a project or any path under one. The default `.` resolves to itself, which is
# /workspaces, the container WORKDIR: `just cd` with no argument lands there.
# Open a fish shell in the container (e.g. `just cd my-project`, or bare for /workspaces).
[group('access')]
[no-exit-message]
cd PROJECT_NAME=".":
    @p="$(just resolve-project '{{ PROJECT_NAME }}')" && docker exec -it -u agent -e COLORTERM -w "/workspaces/$p" {{ CONTAINER }} fish

# The script is passed as the bash -c argument, so it needs no mount of this repo inside
# the container and keeps stdin free for the tools it runs. The report names accounts
# and hosts, so it lands in docs/host/, which is gitignored.
# Write a Markdown overview of the access glab, gh, aws, az, oci and SSH have in the container.
[group('access')]
access-overview:
    @mkdir -p docs/host && docker exec -u agent {{ CONTAINER }} bash -c "$(cat scripts/container/access-overview.sh)" > docs/host/access-overview.md && echo "wrote docs/host/access-overview.md"

# ──────────────────────────────────────────────────────────────────────────────
# Agent sessions
# ──────────────────────────────────────────────────────────────────────────────

# exec.sh runs the agent through docker exec, and stops it in the container when the
# terminal closes; docker exec alone leaves it running there. Every agent recipe uses it.
# It passes -e TERM_PROGRAM, which lets the containerized Claude emit its own terminal
# notification, which the host terminal renders. See docs/guides/agent-notifications.md.
# It also passes -e COLORTERM, for the reason given at the cd recipe.
# ARGS are forwarded to claude, which is what the resume recipes below use; the
# transcripts they resume from live in the claude-config volume, so they survive a stop.
# Step into a project directory and run Claude there (e.g. `just claude my-project`).
[group('sessions')]
[no-exit-message]
claude PROJECT_NAME *ARGS:
    @p="$(just resolve-project '{{ PROJECT_NAME }}')" && bash scripts/agents/exec.sh {{ CONTAINER }} "cd $p; claude --dangerously-skip-permissions {{ ARGS }}"

# RESUME is prefixed to each session id, so cas passes its own resume command and the
# lines it prints stay pasteable. The script prints nothing when no session is running,
# which is how cas tells that from a probe it could not make, so the message for that
# case is added here, only for a terminal. cas captures the output and says itself that
# no agent runs, Claude or other.
# List the Claude sessions running in the container, with how to resume each.
[group('sessions')]
[no-exit-message]
sessions RESUME="just resume-session":
    @out="$(bash scripts/agents/sessions.sh {{ CONTAINER }} "{{ RESUME }}")" && if [ -n "$out" ]; then printf '%s\n' "$out"; elif [ -t 1 ]; then echo "No Claude sessions running in {{ CONTAINER }}." >&2; fi

# Claude reports it itself if that project has no session yet.
# Continue a project's most recent session (e.g. `just resume my-project`).
[group('sessions')]
[no-exit-message]
resume PROJECT_NAME:
    @just claude {{ PROJECT_NAME }} --continue

# Resuming by id ignores the cwd, so this lands in /workspaces (`cd .` from the
# container WORKDIR) and needs no project name.
# Resume one exact session by id, as printed by `just sessions`.
[group('sessions')]
[no-exit-message]
resume-session SESSION_ID:
    @just claude . --resume {{ SESSION_ID }}

# --- Codex ---

# Same shape as `claude` above: the bypass flag is Codex's equivalent of
# --dangerously-skip-permissions, and the container is the sandbox it asks for.
# Codex keeps its state in ~/.codex, a named volume, so its sessions survive a stop.
# Step into a project directory and run Codex there (e.g. `just codex my-project`).
[group('sessions')]
[no-exit-message]
codex PROJECT_NAME *ARGS:
    @p="$(just resolve-project '{{ PROJECT_NAME }}')" && bash scripts/agents/exec.sh {{ CONTAINER }} "cd $p; codex --dangerously-bypass-approvals-and-sandbox {{ ARGS }}"

# `codex resume` filters its picker by cwd, so --last from the project dir is that
# project's most recent session. Codex reports it itself when there is none.
# Codex has no counterpart to `claude agents`, so there is no `codex-sessions`
# recipe and no way to resume one exact Codex session by id from here. Run
# `just codex <project> resume` for Codex's own picker instead.
# Continue a project's most recent Codex session (e.g. `just codex-resume my-project`).
[group('sessions')]
[no-exit-message]
codex-resume PROJECT_NAME:
    @just codex {{ PROJECT_NAME }} resume --last

# --- Pi ---

# Pi has no notification of its own, but ships one as an example extension: it writes
# an OSC 777 sequence when a run settles, which the host terminal renders. Extensions are
# opt-in, so --extension loads it. Find Pi's package from its executable: pnpm writes a
# shell shim that names its target in a `# cmd-shim-target=` line, npm writes a symlink.
# See docs/guides/agent-notifications.md.
PI_NOTIFY_EXTENSION := "(begin; string replace -rf '^# cmd-shim-target=' '' < (command -s pi); or path resolve (command -s pi); end | string replace -r '/dist/.*$' '/examples/extensions/notify.ts')"

# Same shape as `claude` above. Pi runs its tools without an approval prompt; the one
# thing it asks about is the project-local .pi/ files (extensions, skills), and --approve
# trusts them, since the container is the sandbox. Pi keeps its sessions in ~/.pi, a
# named volume, so they survive a stop.
# Step into a project directory and run Pi there (e.g. `just pi my-project`).
[group('sessions')]
[no-exit-message]
pi PROJECT_NAME *ARGS:
    @p="$(just resolve-project '{{ PROJECT_NAME }}')" && bash scripts/agents/exec.sh {{ CONTAINER }} "cd $p; pi --approve --extension {{ PI_NOTIFY_EXTENSION }} {{ ARGS }}"

# Pi stores sessions per cwd, so --continue from the project dir is that project's
# most recent session. Pi reports it itself when there is none. Like Codex, Pi has no
# session index to read ids from here; `just pi <project> --resume` opens its own picker.
# Continue a project's most recent Pi session (e.g. `just pi-resume my-project`).
[group('sessions')]
[no-exit-message]
pi-resume PROJECT_NAME:
    @just pi {{ PROJECT_NAME }} --continue

# --- Oh My Pi ---

# Same shape as `claude` above. --auto-approve skips every tool approval prompt, since
# the container is the sandbox. tools.approvalMode in ~/.omp can say the same, but the
# flag does not depend on what that volume holds. Oh My Pi keeps its sessions in ~/.omp,
# a named volume, so they survive a stop.
# Step into a project directory and run Oh My Pi there (e.g. `just omp my-project`).
[group('sessions')]
[no-exit-message]
omp PROJECT_NAME *ARGS:
    @p="$(just resolve-project '{{ PROJECT_NAME }}')" && bash scripts/agents/exec.sh {{ CONTAINER }} "cd $p; omp --auto-approve {{ ARGS }}"

# Oh My Pi stores sessions per cwd, so --continue from the project dir is that project's
# most recent session. Like Pi, it has no session index to read ids from here;
# `just omp <project> --resume` opens its own picker.
# Continue a project's most recent Oh My Pi session (e.g. `just omp-resume my-project`).
[group('sessions')]
[no-exit-message]
omp-resume PROJECT_NAME:
    @just omp {{ PROJECT_NAME }} --continue

# --- Transcripts ---

# Searches transcript contents, session names included, for Claude, Codex, Pi and
# Oh My Pi on both sides, so it takes no direction: a host session goes to the container,
# a container session to the host. It lands in /tmp/copied-sessions/<agent>-<title>-<id>/,
# as main-session.jsonl next to the
# session's subagents and tool output. The message that says where is also put on the
# clipboard, to paste to the agent on the other side. quote() keeps the shell from
# reading quotes or $ in PATTERN. It needs docker exec, so it refuses to run in the
# container.
# Copy a session transcript that holds PATTERN to /tmp/copied-sessions on the other side.
[group('sessions')]
[no-exit-message]
transcript PATTERN:
    @[ "${DEVCONTAINER:-}" != true ] || { echo "error: run \`just transcript\` on the host" >&2; exit 1; }
    @python3 scripts/agents/transcript.py {{ CONTAINER }} {{ quote(PATTERN) }}

# ──────────────────────────────────────────────────────────────────────────────
# Monitoring (what runs in the container, and the load it puts on it)
# ──────────────────────────────────────────────────────────────────────────────

# /proc is not namespaced, so inside the container top, htop, uptime and free show the
# load and memory of the whole VM. This reads the container's own cgroup instead.
# ARGS go to docker stats, e.g. `just stats --no-stream` for one snapshot.
# Show live CPU, memory, PID and I/O totals for the devcontainer.
[group('monitor')]
stats *ARGS:
    @docker stats {{ ARGS }} {{ CONTAINER }}

# Each agent counts with everything it started (MCP servers, shells, tools), so the
# numbers are what stopping that session gives back. CPU is sampled over one second.
# The script goes in as the -c argument, so it needs no mount of this repo inside the
# container. watch runs in the container, since macOS has none. -x runs python3 without
# a shell, so the script text is not parsed again. -t hides the title, which would print
# that whole script. Ctrl-C stops it.
# It runs as root, not as agent: PSS comes from /proc/<pid>/smaps_rollup, which only the
# owner can read, and PID 1 is root's. The monitor writes no files, so root is safe.
# Show the CPU and memory of the agents, the devcontainer, and the Docker VM, live.
[group('monitor')]
agent-usage:
    @docker exec -it {{ CONTAINER }} watch -t -n 1 -x python3 -c "$(cat scripts/container/agent-usage.py)"

# One row per running agent session, from the same script as `agent-usage` above, so it runs
# the same way: as root, sent in as -c text, under watch. Claude sessions show their name,
# status and title from Claude's own session index; Codex, Pi and Oh My Pi keep none, so
# they show their project. -n 2 leaves time to read: each run samples CPU for one second.
# Show each agent session live: name, status, uptime, CPU, memory, project and title.
[group('monitor')]
agent-sessions:
    @docker exec -it {{ CONTAINER }} watch -t -n 2 -x python3 -c "$(cat scripts/container/agent-usage.py)" --sessions

# --forest shows which agent started which child process. ww keeps the full command
# lines: without a terminal on stdout, ps cuts them to 80 columns.
# List the processes in the devcontainer as a tree.
[group('monitor')]
ps:
    @docker exec {{ CONTAINER }} ps -eo pid,user,%cpu,%mem,rss,etime,args --forest ww

# The per-process numbers are right, but the header bars show the whole VM, for the
# reason given at `stats` above. Use `just stats` for the container's totals.
# Open htop in the devcontainer (F5 toggles the process tree).
[group('monitor')]
top:
    @docker exec -it -u agent {{ CONTAINER }} htop

# ──────────────────────────────────────────────────────────────────────────────
# Setup (fresh machine, after a rebuild)
# ──────────────────────────────────────────────────────────────────────────────

# The compose file declares them `external: true`, so they must exist before
# `devcontainer up` / `docker compose up`. `just up` runs this first, so an update that adds
# a volume needs no extra step; run it by hand before `devcontainer up` or plain compose.
# Create the named volumes referenced by .devcontainer/docker-compose.yml (idempotent).
[group('setup')]
init-volumes:
    #!/usr/bin/env bash
    set -euo pipefail
    for v in claude-config gitlab-duo-config gitlab-cli-config aws-cli-config azure-cli-config oracle-cli-config opencode-config opencode-auth cursor-state vscode-state fish-history ssh-config gemini-config codex-config pi-config omp-config agents-config ccstatusline-config xdg-config herdr-core-state backups docker-certs docker-data; do
        name="coding-agent-sandbox-$v"
        if ! docker volume inspect "$name" >/dev/null 2>&1; then
            docker volume create "$name"
        fi
    done

# Chown all named-volume mount targets back to agent:agent (fresh volumes are root-owned).
[group('setup')]
fix-volume-permissions:
    bash scripts/container/fix-volume-permissions.sh

# Runs extensions/install.sh from the coding-agent-config repo cloned in ~/repositories.
# Skipped during the image build (the ~/.claude dir is a mounted volume); run once the container is up.
# Install agent extensions (Claude plugins/skills/MCP servers) in the running devcontainer.
[group('setup')]
install-extensions:
    docker exec -it -u agent {{ CONTAINER }} bash -lc "cd ~/repositories/coding-agent-config && ./extensions/install.sh"

# Update Pi, Oh My Pi, Claude Code, and Codex locally and, from the host, in the devcontainer.
[group('setup')]
update-agents:
    #!/usr/bin/env bash
    status=0
    export UPDATE_AGENTS_COLOR=0
    if [[ -t 1 && "${TERM:-}" != dumb && -z "${NO_COLOR:-}" ]]; then
        export UPDATE_AGENTS_COLOR=1
    fi
    bash scripts/agents/update.sh || status=1
    if [[ "${DEVCONTAINER:-}" != true ]]; then
        docker exec -e UPDATE_AGENTS_COLOR -u agent {{ CONTAINER }} bash {{ SANDBOX_DIR }}/scripts/agents/update.sh || status=1
    fi
    exit "$status"

# `just update-agents` on the host also updates the host, so from the host this re-runs
# itself in the devcontainer. -it lets mise and `claude plugin update` prompt when they need to.
# Bump the mise.toml pins and update the agents, in the devcontainer (rebuild afterwards).
[group('setup')]
update:
    @if [ "${DEVCONTAINER:-}" = true ]; then just bump && just update-agents; else docker exec -it -u agent -w {{ SANDBOX_DIR }} {{ CONTAINER }} just update; fi

# ──────────────────────────────────────────────────────────────────────────────
# Backup (the named config volumes)
# ──────────────────────────────────────────────────────────────────────────────

# restic writes encrypted snapshots to ~/Backups/coding-agent-sandbox (or
# SANDBOX_BACKUP_REPO). The first backup creates config/.restic-password; keep a copy
# of it elsewhere. The cursor-state and vscode-state volumes and the project bind
# mounts are not backed up. See scripts/container/backup.sh.

# The volume list comes from the compose file, so a new volume is backed up without a
# change here. Only the base file: it declares every named volume.
# Back up the config volumes, then keep 7 daily, 4 weekly and 6 monthly snapshots.
[group('backup')]
backup:
    @bash scripts/container/backup.sh backup $(docker compose -f .devcontainer/docker-compose.yml config --volumes)

# List the backup snapshots.
[group('backup')]
backups:
    @bash scripts/container/backup.sh snapshots

# VOLUME is a name without the coding-agent-sandbox- prefix (claude-config), or `all`.
# Asks before it stops the container, and starts it again when the restore is done.
# Restore a config volume, or all of them, from a backup snapshot.
[group('backup')]
[no-exit-message]
restore VOLUME SNAPSHOT="latest":
    @bash scripts/container/backup.sh restore {{ CONTAINER }} {{ VOLUME }} {{ SNAPSHOT }}

# Verify the backup repository.
[group('backup')]
backup-check:
    @bash scripts/container/backup.sh check

# ──────────────────────────────────────────────────────────────────────────────
# Projects (the bind mounts under /workspaces)
# ──────────────────────────────────────────────────────────────────────────────

# A group mount puts an org dir under ~/Repositories at /workspaces/groups/<org>, so a
# repo cloned there later shows up without a restart. A project mount puts one dir from
# outside that tree at /workspaces/projects/<name>. A project is a git repo in a group,
# at any depth, or a project mount. The first four recipes read the mounts, the last
# three change them. See docs/guides/mounting-projects.md.

# The projects are the git repos in the group mounts, at any depth, and the project
# mounts, read from the container, which is what the agents see. Each line is a key:
# the path below groups/ or projects/, such as acme/renovate. A mount added since the
# container was created is in the override and not there yet.
# List the mounted projects.
[group('projects')]
projects:
    @bash scripts/projects/list.sh {{ CONTAINER }}

# Reads the override and compares it with the container, so it also shows the mounts
# that `just up` has not applied yet, and host directories that are gone. `projects`
# above stays the plain list, since resolve-project and cas read its output.
# Show the group and project mounts as a table: kind, name, state, repos and host source.
[group('projects')]
projects-table:
    @bash scripts/projects/table.sh {{ CONTAINER }}

# The same mounts as `projects-table`, each as a heading with its project keys below.
# Show each group and project mount with the projects in it.
[group('projects')]
projects-grouped:
    @bash scripts/projects/table.sh {{ CONTAINER }} --group

# Used by `claude`, `codex` and `cd` above, so an unmounted name is one message instead
# of an agent running in /workspaces on the whole tree. `repo`, `org/repo` and
# ~/Repositories/org/repo all resolve to groups/org/repo, and anything after the repo is
# kept, so `repo/src` resolves to groups/org/repo/src. A name that two repos share is an
# error that lists both keys.
#
# CLI names the front end the refusal points at, since cas has its own names for the
# listing and the mount command. cas passes `cas`.
# no-exit-message: "not mounted" is an answer, not a failed recipe. Keep the description
# below it, just takes the last comment line as its `--list` text.
# Resolve a project name to its path under /workspaces, or refuse it.
[group('projects')]
[no-exit-message]
resolve-project PROJECT CLI="just":
    @bash scripts/projects/resolve.sh {{ CONTAINER }} "{{ PROJECT }}" {{ CLI }}

# The three recipes below edit the mounts. Their logic lives in scripts/projects/,
# whose lib.sh owns the override path and the mount line format. All three are prefixed
# with `@`: `cas` calls them and shows what they print, so the echoed command line would
# be noise in its output.

# ARGS are `[--dry-run] [--group | --project] <path> [consistency]`. A path under
# ~/Repositories (`acme`, `acme/renovate`) mounts its org as /workspaces/groups/<org>;
# any other absolute path mounts as /workspaces/projects/<name>. --group and --project
# name the kind instead, so --project mounts one repo from ~/Repositories on its own.
# Exits 3 when a mount already holds the path.
# --dry-run prints what it would mount and changes nothing, so cas can skip its restart
# question on that exit 3. See docs/guides/mounting-projects.md.
# positional-arguments: passes each argument as one word, so a path with a space stays
# whole. no-exit-message: that exit 3 is a normal outcome, not a failed recipe. Keep the
# description below it, just takes the last comment line as its `--list` text.
# Append a group or project bind mount to the compose override (apply it with `just up`).
[group('projects')]
[no-exit-message]
[positional-arguments]
add-project +ARGS:
    @bash scripts/projects/add.sh "$@"

# PATH is below /workspaces, the way `resolve-project` prints it: a mount such as
# groups/acme, or a path inside one such as groups/acme/renovate. Prints the host
# directory it comes from, so a caller can show what a rename moves before it moves it.
# Exits 1 when no mount holds the path.
# no-exit-message: "not mounted" is an answer, not a failed recipe. Keep the
# description below it, just takes the last comment line as its `--list` text.
# Print the host directory a path in a mount comes from.
[group('projects')]
[no-exit-message]
project-source PATH:
    @bash scripts/projects/source.sh "{{ PATH }}"

# OLD is below /workspaces, the way `resolve-project` prints it. A mount (groups/acme,
# projects/chezmoi) is renamed in both places at once: the directory on the host, and
# the mount line. Renaming only one leaves the other pointing at a name that is gone,
# and docker recreates a mount whose source is missing as an empty dir on the host.
# Applying it is the caller's job, with `just up`. A path inside a mount
# (groups/acme/renovate) is moved on the host only, and exits 4: the mount shows the new
# name at once, so no restart is needed.
#
# NEW is one directory name, not a path: the directory keeps its parent. Exits 2 on a bad
# name, and 1 when OLD is not in a mount, the new mount name is taken, or the
# directories are not in the state a rename needs.
# no-exit-message: those refusals and the exit 4 are answers, not failed recipes. Keep
# the description below it, just takes the last comment line as its `--list` text.
# Rename a mount, or a repo in a group, on the host and in /workspaces.
[group('projects')]
[no-exit-message]
rename-project OLD NEW:
    @bash scripts/projects/rename.sh "{{ OLD }}" "{{ NEW }}"

# ──────────────────────────────────────────────────────────────────────────────
# Image builds
# ──────────────────────────────────────────────────────────────────────────────

# Tool and language versions are pinned in mise.toml (single source of truth).
# To bump: edit the version in mise.toml, then rebuild. See docs/guides/version-management.md.

TZ := env("TZ", "Europe/Amsterdam")
VERSION := "local"

# Build all five images (base -> node -> tooling -> python -> agent).
[group('build')]
build: build-base build-node build-tooling build-python build-agent

# --- One layer at a time, in chain order ---

# Tags :latest for the node stage FROM. No personal state baked in: git identity, ssh config
# and keys are injected at runtime via .devcontainer/docker-compose.override.yml bind mounts.
# Base devcontainer image (OS apt packages + shell/identity + mise, no Node, no developer tooling).
[group('build')]
build-base:
    docker build \
        --build-arg TZ="{{ TZ }}" \
        --build-arg IMAGE_VERSION="{{ VERSION }}-$(date +%Y%m%d%H%M%S)" \
        --tag "{{ IMAGE_BASE }}:{{ VERSION }}" \
        --tag "{{ IMAGE_BASE }}:latest" \
        --file Dockerfile.base \
        .

# Node layer on top of {{ IMAGE_BASE }}:latest (node/pnpm/yarn + all npm-global packages).
[group('build')]
build-node:
    docker build \
        --build-arg BASE_IMAGE="{{ IMAGE_BASE }}:latest" \
        --tag "{{ IMAGE_NODE }}:{{ VERSION }}" \
        --tag "{{ IMAGE_NODE }}:latest" \
        --file Dockerfile.node \
        .

# Tooling layer on top of {{ IMAGE_NODE }}:latest (general non-node dev tooling).
[group('build')]
build-tooling:
    docker build \
        --build-arg BASE_IMAGE="{{ IMAGE_NODE }}:latest" \
        --tag "{{ IMAGE_TOOLING }}:{{ VERSION }}" \
        --tag "{{ IMAGE_TOOLING }}:latest" \
        --file Dockerfile.tooling \
        .

# Python + Playwright layer on top of {{ IMAGE_TOOLING }}:latest (run after build-tooling or publish of :latest).
[group('build')]
build-python:
    docker build \
        --build-arg BASE_IMAGE="{{ IMAGE_TOOLING }}:latest" \
        --tag "{{ IMAGE_PYTHON }}:{{ VERSION }}" \
        --tag "{{ IMAGE_PYTHON }}:latest" \
        --file Dockerfile.python \
        .

# Agent layer on top of {{ IMAGE_PYTHON }}:latest (top of chain; the image the devcontainer runs).
[group('build')]
build-agent:
    docker build \
        --build-arg BASE_IMAGE="{{ IMAGE_PYTHON }}:latest" \
        --tag "{{ IMAGE_AGENT }}:{{ VERSION }}" \
        --tag "{{ IMAGE_AGENT }}:latest" \
        --file Dockerfile.agent \
        .

# sbx template load reads a tar file. A named pipe streams the image into it, so no 17 GB tar
# lands on disk. docker image save refuses a pipe as -o, but writes to one on stdout.
# Experiment: build the sbx adapter on {{ IMAGE_AGENT }}:latest and load it into Docker Sandboxes.
[group('build')]
build-sbx:
    #!/usr/bin/env bash
    set -euo pipefail
    docker build \
        --build-arg BASE_IMAGE="{{ IMAGE_AGENT }}:latest" \
        --tag "{{ IMAGE_SBX }}" \
        --file Dockerfile.sbx \
        .
    fifo="$(mktemp -u)"
    mkfifo "$fifo"
    docker image save "{{ IMAGE_SBX }}" > "$fifo" &
    writer=$!
    # When sbx fails before it opens the pipe, the writer stays blocked in its open of the pipe.
    trap 'kill "$writer" 2>/dev/null || true; rm -f "$fifo"' EXIT
    sbx template load "$fifo"
    wait "$writer"
    echo "Run: sbx run --pull never -t {{ IMAGE_SBX }} claude <project-dir>"

# ──────────────────────────────────────────────────────────────────────────────
# Mise (tool versions in mise.toml)
# ──────────────────────────────────────────────────────────────────────────────

# --bump compares against the newest release, not only the range in the pin, so
# `node = "26"` also reports 27. --local skips the tools in your global mise config.
# Pins of `latest` never show. This only lists; edit mise.toml yourself, then rebuild.
# List the mise.toml pins that have a newer release.
[group('mise')]
outdated:
    mise outdated --bump --local

# `mise upgrade --bump` installs each new version before it rewrites the pin, and
# keeps the pin's precision (`26` becomes `27`). From the host it re-runs itself in the
# devcontainer (DEVCONTAINER, set in Dockerfile.base), so those installs never land
# on the host, and k3s, which ships Linux binaries only, always has a platform. -t, on a
# terminal only, lets mise prompt and show progress.
# ARGS go to mise, e.g. `just bump --dry-run` or `just bump pnpm yarn`.
# Bump the mise.toml pins to their newest release, in the devcontainer (rebuild afterwards).
[group('mise')]
[no-exit-message]
bump *ARGS:
    @if [ "${DEVCONTAINER:-}" = true ]; then set -x; mise upgrade --bump --local {{ ARGS }}; else docker exec -i $([ -t 0 ] && echo -t) -u agent -w {{ SANDBOX_DIR }} {{ CONTAINER }} just bump {{ ARGS }}; fi

# ──────────────────────────────────────────────────────────────────────────────
# Registry
# ──────────────────────────────────────────────────────────────────────────────

# Pull all images from GitHub Container Registry with latest tag.
[group('registry')]
pull:
    docker pull {{ IMAGE_BASE }}:latest
    docker pull {{ IMAGE_NODE }}:latest
    docker pull {{ IMAGE_TOOLING }}:latest
    docker pull {{ IMAGE_PYTHON }}:latest
    docker pull {{ IMAGE_AGENT }}:latest

# ──────────────────────────────────────────────────────────────────────────────
# Docker maintenance
# ──────────────────────────────────────────────────────────────────────────────

# Show what Docker is using disk on (images, containers, volumes, build cache).
[group('maintenance')]
disk-usage:
    docker system df

# Safe: keeps named volumes and in-use images. Add `-a` yourself for a deeper clean.
# Remove stopped containers, unused networks, dangling images and build cache.
[group('maintenance')]
prune:
    docker system prune -f

# Remove dangling images (untagged <none> layers left behind by rebuilds).
[group('maintenance')]
prune-images:
    docker image prune -f

# Reclaim build cache only (leaves images/containers alone).
[group('maintenance')]
prune-build-cache:
    docker builder prune -f

# ──────────────────────────────────────────────────────────────────────────────
# Watchtower — auto-pull private GHCR images (compose service + just watchtower-update)
# ──────────────────────────────────────────────────────────────────────────────

# --- Auth (inline config; not ~/.docker osxkeychain) ---
WATCHTOWER_DOCKER_CONFIG := "config/.watchtower-docker"
WATCHTOWER_DOCKER_CONFIG_FILE := WATCHTOWER_DOCKER_CONFIG + "/config.json"

# Sync config from $GHCR_TOKEN (or `gh`); once per machine / after token rotation. Pass --force to rewrite.
[group('watchtower')]
sync-watchtower-ghcr-auth *args:
    bash scripts/watchtower/sync-ghcr-auth.sh {{ args }}

# Fail if config missing (run sync-watchtower-ghcr-auth first).
[group('watchtower')]
watchtower-auth-check:
    #!/usr/bin/env bash
    set -euo pipefail
    f="{{ WATCHTOWER_DOCKER_CONFIG_FILE }}"
    if [[ ! -f "$f" ]]; then
        echo "error: missing $f — run: just sync-watchtower-ghcr-auth" >&2
        exit 1
    fi
    if ! grep -q '"ghcr.io"' "$f" || ! grep -q '"auth"' "$f"; then
        echo "error: $f has no ghcr.io auth — run: just sync-watchtower-ghcr-auth" >&2
        exit 1
    fi

# --- Run ---
# One-shot pull + recreate labeled containers (--debug: progress during pull).
[group('watchtower')]
watchtower-update: watchtower-auth-check
    #!/usr/bin/env bash
    set -euo pipefail
    echo "Watchtower: checking labeled containers (GHCR HEAD, then pull if digest changed)."
    echo "  Large images can take minutes; --debug logs pull start/end (no layer progress)."
    docker run --rm \
        -e DOCKER_API_VERSION=1.44 \
        -e DOCKER_CONFIG=/config \
        -v /var/run/docker.sock:/var/run/docker.sock \
        -v "$(pwd)/{{ WATCHTOWER_DOCKER_CONFIG }}:/config:ro" \
        ghcr.io/nicholas-fedor/watchtower:latest \
        --run-once --cleanup --label-enable --debug

# Reload compose Watchtower after sync.
[group('watchtower')]
restart-watchtower:
    docker compose {{ COMPOSE_FILES }} restart watchtower
