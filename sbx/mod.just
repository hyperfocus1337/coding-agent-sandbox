# Recipes for the sandbox of Docker Sandboxes (sbx): `just sbx <recipe>`.
# See docs/sandboxes/README.md. The recipes run in this folder, except `run`.

# The agent image with the sudo rule of Dockerfile.sbx, as an sbx template. `build` makes this
# one on the local agent image and loads it into sbx.
LOCAL_IMAGE := "coding-agent-sandbox/template:local"

# The template that CI pushes to GHCR. sbx pulls the newest one at each create, so `build` is
# not necessary. See docs/sandboxes/template.md.
REGISTRY_IMAGE := "ghcr.io/hyperfocus1337/coding-agent-sandbox/template:latest"

# The template of a new sandbox. SBX_TEMPLATE names another image in a registry in its place,
# and an empty SBX_TEMPLATE takes the local template.
IMAGE := if env("SBX_TEMPLATE", REGISTRY_IMAGE) == "" { LOCAL_IMAGE } else { env("SBX_TEMPLATE", REGISTRY_IMAGE) }

# The sandbox of the recipes. It mounts the folders of the mount list, mounts.yml. SBX_NAME names
# another sandbox, with the same template, kit and folders: `SBX_NAME=example just sbx run fish`.
NAME := env("SBX_NAME", "coding-agent-sandbox")

# The devcontainer of the coding-agent-container repository. `seed` copies the agent state from
# it, when it runs.
CONTAINER := "coding-agent-sandbox-devcontainer"

# This repository and the coding-agent-config repository next to it. The sandbox mounts each
# folder at its path on the Mac, so these are their paths in the sandbox too.
ROOT := parent_directory(source_directory())
CONFIG_DIR := parent_directory(ROOT) / "coding-agent-config"

# The recipes for the cloud of Docker Sandboxes: `just sbx cloud <recipe>`, in cloud.just.
mod cloud

# List the sbx recipes (default when running `just sbx` with no recipe).
default:
    @just --justfile "{{ justfile() }}" --list sbx --unsorted

# The recipes with more than a few lines are scripts in scripts/sbx/. Each script explains
# itself in its header comment.

# Create the sandbox, when it does not exist, with the template, the kit and the folders.
[group('sandbox')]
create: (_create "")

# FLAGS: --no-config for a create without the agent config. See the header of create.sh.
_create FLAGS:
    @bash ../scripts/sbx/setup/host/create.sh "{{ NAME }}" "{{ IMAGE }}" "{{ LOCAL_IMAGE }}" {{ FLAGS }}

# sbx has no start command. `sbx exec` starts a stopped sandbox, and the kit keeps it running.

# Create the sandbox, when it does not exist, and start it.
[group('sandbox')]
start: keys create
    @sbx exec "{{ NAME }}" true

# Stop the sandbox. Its disk and its folders stay.
[group('sandbox')]
stop:
    sbx stop "{{ NAME }}"

# The shared folders of the kit and the project folders are on the Mac, so they stay. The disk
# of the sandbox goes, with the packages and the Docker images that an agent installed on it.

# Remove the sandbox. The next `start` or `run` creates a new one.
[group('sandbox')]
rm:
    sbx rm --force "{{ NAME }}"

# Print the state of the sandbox: running, stopped, or missing when it does not exist.
[group('sandbox')]
status:
    @sbx ls --format json | jq -r --arg name "{{ NAME }}" '[.[] | select(.name == $name) | .status][0] // "missing"'

# positional-arguments: passes each argument as one word, so an agent argument with a space
# stays whole. no-exit-message: "not mounted" is an answer, not a failed recipe. Keep the
# description below it, just takes the last comment line as its `--list` text.
# Start an agent in the sandbox, in a folder that the sandbox mounts (default: this folder).
[group('sandbox')]
[no-cd]
[no-exit-message]
[positional-arguments]
run AGENT FOLDER="." *ARGS: keys create
    @bash "{{ source_directory() }}/../scripts/sbx/run/run.sh" "{{ NAME }}" "$@"

# --table and --group read the mount list and compare it with the sandbox, so they also show a
# mount that waits for a new sandbox. They need no running sandbox.

# List the projects (no VIEW), or the mounts with their state: --table, or --group.
[group('projects')]
[no-exit-message]
[positional-arguments]
projects VIEW="":
    @bash ../scripts/sbx/setup/host/projects.sh ${1:+"$1" "{{ NAME }}"}

# Print the folder on the Mac that a project name or a path means, or refuse it.
[group('projects')]
[no-exit-message]
[positional-arguments]
resolve-project PROJECT:
    @bash ../scripts/sbx/setup/host/projects.sh "$1"

# The mount recipes of the Justfile name a folder by its path below /workspaces of the
# devcontainer, such as groups/acme/renovate. `cbx rename` gets that name here.

# Print the name that `just rename-project` takes for a project name or a path.
[group('projects')]
[no-exit-message]
[positional-arguments]
mount-path PROJECT:
    @bash ../scripts/sbx/setup/host/projects.sh --mount "$1"

# RESUME is the command of the caller that resumes a session. Each line ends in that command,
# the session id and the folder of the session, so cbx passes `cbx resume claude`.

# List the Claude sessions that run in the sandbox, with the command that resumes each.
[group('sessions')]
[no-exit-message]
[positional-arguments]
sessions RESUME:
    @AGENT_RUNTIME=sbx bash ../scripts/agents/sessions.sh "{{ NAME }}" "$1"

# The script searches the Mac and the sandbox, and copies the session that you pick to
# /tmp/copied-sessions on the side where it is not.

# Copy a session transcript that holds PATTERN to the other side, the Mac or the sandbox.
[group('sessions')]
[no-exit-message]
[positional-arguments]
transcript PATTERN:
    @AGENT_RUNTIME=sbx python3 ../scripts/agents/transcript.py "{{ NAME }}" "$1"

# List the agent sessions that run in the sandbox: the folder and the agent of each.
[group('sessions')]
[no-exit-message]
agents:
    @bash ../scripts/sbx/run/agents.sh "{{ NAME }}"

# `sbx rm` deletes these files, so `cbx --recreate` shows them before it asks.

# List the scratch files of the agents in the sandbox: the size and the newest entries.
[group('sessions')]
[no-exit-message]
scratch:
    @bash ../scripts/sbx/run/scratch.sh "{{ NAME }}"

# A closed terminal stops the view in the sandbox too. See the header of top.sh.

# Watch the sandbox: agent CPU and memory (no VIEW), --sessions, --htop, --ps, or --stats.
[group('sessions')]
[no-exit-message]
[positional-arguments]
top VIEW="":
    @bash ../scripts/sbx/run/top.sh "{{ NAME }}" "$@"

# sbx template load reads a tar file. A named pipe streams the image into it, so no 17 GB tar
# lands on disk. docker image save refuses a pipe as -o, but writes to one on stdout. The base
# image is the default of Dockerfile.sbx: the local agent:latest.

# Build the sbx template from Dockerfile.sbx and load it into Docker Sandboxes.
[group('setup')]
build:
    #!/usr/bin/env bash
    set -euo pipefail
    docker build --tag "{{ LOCAL_IMAGE }}" --file ../Dockerfile.sbx ..
    fifo="$(mktemp -u)"
    mkfifo "$fifo"
    docker image save "{{ LOCAL_IMAGE }}" > "$fifo" &
    writer=$!
    # When sbx fails before it opens the pipe, the writer stays blocked in its open of the pipe.
    trap 'kill "$writer" 2>/dev/null || true; rm -f "$fifo"' EXIT
    sbx template load "$fifo"
    wait "$writer"
    echo "Run: just sbx run claude <folder>"

# sbx pulls a template only when it creates a sandbox, so this creates one and removes it. The
# local template needs no pull. `cbx --recreate` runs this before it removes the sandbox.

# Get the template of a registry into Docker Sandboxes, so that the next create needs no pull.
[group('setup')]
pull-template:
    @bash ../scripts/sbx/setup/host/pull.sh "{{ NAME }}" "{{ IMAGE }}" "{{ LOCAL_IMAGE }}"

# sbx forwards the SSH agent of the Mac into a sandbox, and a sandbox can use each key in that
# agent. So this loads only the keys that SBX_SSH_KEYS names (.env): file names in ~/.ssh, or
# absolute paths. The agent loses its keys at a restart of the Mac, so `run` does this each time.

# Load the SSH keys for the agents into the SSH agent of the Mac.
[group('setup')]
keys:
    #!/usr/bin/env bash
    set -euo pipefail
    for key in ${SBX_SSH_KEYS:-}; do
        case "$key" in /*) ;; *) key="$HOME/.ssh/$key" ;; esac
        ssh-add -q --apple-use-keychain "$key"
    done
    if ! ssh-add -l >/dev/null 2>&1; then
        echo "Warning: the SSH agent has no keys, so a sandbox cannot use SSH." >&2
        echo "Set SBX_SSH_KEYS in .env. See docs/sandboxes/connections.md." >&2
    fi

# A sandbox that the seed creates gets no agent config: the apply would fill the folders first.

# Fill the shared folders of the kit from the devcontainer and from config/.
[group('setup')]
seed: (_create "--no-config")
    @bash ../scripts/sbx/setup/host/seed.sh "{{ NAME }}" "{{ CONTAINER }}"

# A tool on the Mac reads the sessions of the sandbox below this folder, as below a home folder.
# `create` makes the links. Run this after a change of the kit.

# Link the shared folders of the kit below one folder on the Mac, and print that folder.
[group('setup')]
home:
    @bash ../scripts/sbx/setup/host/home.sh "{{ NAME }}"

# All sandboxes with the agent-state kit share one ~/.ssh folder on the Mac, for the SSH client
# config and the public keys. `seed` fills it.

# Print the folder on the Mac that the sandboxes mount at ~/.ssh.
[group('setup')]
ssh-dir:
    #!/usr/bin/env bash
    set -euo pipefail
    for name in $(sbx ls -q); do
        dir="$(sbx inspect "$name" --format json | jq -r '.mounts["/home/agent/.ssh"] // empty')"
        if [[ -n "$dir" ]]; then
            echo "$dir"
            exit 0
        fi
    done
    echo "No sandbox has the agent-state kit. Create one first: just sbx create" >&2
    exit 1

# Herdr reaches the sandbox through scripts/sbx/run/herdr.sh, which does not start a stopped sandbox.
# The machine has the name `sbx`. A machine that was added with `sbx exec` as its command starts
# the sandbox again after each stop: remove it first with `hc machine rm sbx`.

# Add the sandbox to the machines of the Herdr on the Mac.
[group('setup')]
herdr-add:
    hc machine add --via '{{ ROOT }}/scripts/sbx/run/herdr.sh {{ NAME }} sh -c' --name sbx

# The Herdr app of a phone reads a machine only over SSH. The server runs on the Mac and sends each
# connection into the sandbox. The launchd agent local.hyperfocus.sbx-sshd of the chezmoi
# repository keeps it running. See docs/sandboxes/workaround.md.

# Serve SSH for the Herdr app of a phone, in the foreground, on the Tailscale address of the Mac.
[group('setup')]
sshd:
    @bash ../scripts/sbx/run/sshd.sh "{{ NAME }}"

# The recipes below run a recipe of the Justfile in the sandbox.
# The sandbox has DEVCONTAINER=true from the image, so such a recipe does its work there. What
# they install is on the disk of the sandbox, which `rm` deletes.

# Install the agent extensions (Claude plugins, skills, MCP servers) in the sandbox.
[group('updates')]
install-extensions:
    sbx exec -it -w "{{ CONFIG_DIR }}" "{{ NAME }}" just extensions

# Update Pi, Oh My Pi, Claude Code and Codex on the Mac and in the sandbox.
[group('updates')]
update-agents:
    #!/usr/bin/env bash
    status=0
    export UPDATE_AGENTS_COLOR=0
    if [[ -t 1 && "${TERM:-}" != dumb && -z "${NO_COLOR:-}" ]]; then
        export UPDATE_AGENTS_COLOR=1
    fi
    bash ../scripts/agents/update.sh || status=1
    sbx exec -e "UPDATE_AGENTS_COLOR=$UPDATE_AGENTS_COLOR" "{{ NAME }}" bash "{{ ROOT }}/scripts/agents/update.sh" || status=1
    exit "$status"

# ARGS go to mise, as for `just bump`. -t, on a terminal only, lets mise prompt and show progress.

# Bump the mise.toml pins to their newest release, in the sandbox (build the images afterwards).
[group('updates')]
[no-exit-message]
[positional-arguments]
bump *ARGS:
    @sbx exec -i $([ -t 0 ] && echo -t) -w "{{ ROOT }}" "{{ NAME }}" just bump "$@"

# Bump the mise.toml pins and update the agents, in the sandbox (build the images afterwards).
[group('updates')]
update:
    @sbx exec -it -w "{{ ROOT }}" "{{ NAME }}" just update

# restic writes encrypted snapshots of the shared folders of the kit to
# ~/Backups/coding-agent-sandbox-sbx (or SANDBOX_BACKUP_REPO), with the password of
# config/.restic-password. The project folders are not in the backup. See the header of
# backup.sh.

# Back up the shared folders of the kit, then keep 7 daily, 4 weekly and 6 monthly snapshots.
[group('backup')]
backup:
    @bash ../scripts/sbx/maintenance/backup.sh backup "{{ NAME }}"

# List the backup snapshots.
[group('backup')]
backups:
    @bash ../scripts/sbx/maintenance/backup.sh snapshots

# FOLDER is a path below the home of the sandbox, such as .claude or .config/gh, or `all`. For
# a sandbox that runs, it lists the agent sessions, asks, and stops the sandbox. It starts the
# sandbox again after the restore.

# Restore a shared folder of the kit, or all of them, from a backup snapshot.
[group('backup')]
[no-exit-message]
[positional-arguments]
restore FOLDER SNAPSHOT="latest":
    @bash ../scripts/sbx/maintenance/backup.sh restore "{{ NAME }}" "$@"

# Verify the backup repository.
[group('backup')]
backup-check:
    @bash ../scripts/sbx/maintenance/backup.sh check

# `sbx df` is the disk that Docker Sandboxes uses on the Mac, for the templates and the
# sandboxes. The other lines are the disks of the sandbox, and the Docker in it. `sbx exec`
# starts a stopped sandbox, so both recipes do.

# Show the disk use of Docker Sandboxes on the Mac, of the sandbox, and of the Docker in it.
[group('maintenance')]
disk-usage:
    @sbx df
    @sbx exec "{{ NAME }}" sh -c 'df -h / /var/lib/docker && docker system df'

# The answer is for a sandbox with a template of a registry. See the header of outdated.sh.

# Tell whether the registry has a newer template than the one of the sandbox.
[group('maintenance')]
[no-exit-message]
outdated:
    @bash ../scripts/sbx/maintenance/outdated.sh "{{ NAME }}"

# Safe: keeps the volumes and the images in use. The templates on the Mac are not in it, see
# "Measured cost" in docs/sandboxes/template.md.

# Remove stopped containers, unused networks, dangling images and build cache of the Docker in the sandbox.
[group('maintenance')]
prune:
    sbx exec "{{ NAME }}" docker system prune -f

# The report names accounts and hosts, so it lands in docs/host/, which is gitignored. The script
# goes in as the bash -c argument. `keys` runs first, because without keys in the SSH agent of
# the Mac each SSH probe reports a rejected key.

# Write a Markdown overview of the access that glab, gh, aws, az, oci and SSH have in the sandbox.
[group('maintenance')]
access-overview: keys
    @mkdir -p ../docs/host && sbx exec "{{ NAME }}" bash -c "$(cat ../scripts/sbx/maintenance/access-overview.sh)" > ../docs/host/access-overview-sbx.md && echo "wrote docs/host/access-overview-sbx.md"
