# Recipes for the sandbox of Docker Sandboxes (sbx): `just sbx <recipe>`.
# See docs/sandboxes/README.md. The recipes run in this folder, except `run`.

# The agent image with the sudo rule of Dockerfile.sbx, as an sbx template. Local only, not
# published.
IMAGE := "coding-agent-sandbox/devcontainer-sbx:local"

# The sandbox of the recipes. It mounts the folders of the mount list, mounts.yml. SBX_NAME names
# another sandbox, with the same template, kit and folders: `SBX_NAME=example just sbx run fish`.
NAME := env("SBX_NAME", "coding-agent-sandbox")

# The devcontainer of the coding-agent-container repository. `seed` copies the agent state from
# it, when it runs.
CONTAINER := "coding-agent-sandbox-devcontainer"

# The name of the template image in a registry that the cloud can pull, such as
# docker.io/acme/coding-agent-sandbox:latest. `cloud-image` pushes it, and `cloud-create` starts a
# sandbox from it.
CLOUD_IMAGE := env("SBX_CLOUD_IMAGE", "")
# The image chain of the cloud template: the agent layer on python, without the extras layer.
CLOUD_BASE := "ghcr.io/hyperfocus1337/coding-agent-sandbox/devcontainer-python:latest"
CLOUD_AGENT := "coding-agent-sandbox/devcontainer-agent:cloud"

# This repository and the coding-agent-config repository next to it. The sandbox mounts each
# folder at its path on the Mac, so these are their paths in the sandbox too.
ROOT := parent_directory(source_directory())
CONFIG_DIR := parent_directory(ROOT) / "coding-agent-config"

# List the sbx recipes (default when running `just sbx` with no recipe).
default:
    @just --justfile "{{ justfile() }}" --list sbx --unsorted

# The recipes with more than a few lines are scripts in scripts/sbx/. Each script explains
# itself in its header comment.

# Create the sandbox, when it does not exist, with the template, the kit and the folders.
[group('sandbox')]
create:
    @bash ../scripts/sbx/create.sh "{{ NAME }}" "{{ IMAGE }}"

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
    @bash "{{ source_directory() }}/../scripts/sbx/run.sh" "{{ NAME }}" "$@"

# --table and --group read the mount list and compare it with the sandbox, so they also show a
# mount that waits for a new sandbox. They need no running sandbox.

# List the projects (no VIEW), or the mounts with their state: --table, or --group.
[group('projects')]
[no-exit-message]
[positional-arguments]
projects VIEW="":
    @bash ../scripts/sbx/projects.sh ${1:+"$1" "{{ NAME }}"}

# Print the folder on the Mac that a project name or a path means, or refuse it.
[group('projects')]
[no-exit-message]
[positional-arguments]
resolve-project PROJECT:
    @bash ../scripts/sbx/projects.sh "$1"

# The mount recipes of the Justfile name a folder by its path below /workspaces of the
# devcontainer, such as groups/acme/renovate. `cbx rename` gets that name here.

# Print the name that `just rename-project` takes for a project name or a path.
[group('projects')]
[no-exit-message]
[positional-arguments]
mount-path PROJECT:
    @bash ../scripts/sbx/projects.sh --mount "$1"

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
    @bash ../scripts/sbx/agents.sh "{{ NAME }}"

# A closed terminal stops the view in the sandbox too. See the header of top.sh.

# Watch the sandbox: agent CPU and memory (no VIEW), --sessions, --htop, --ps, or --stats.
[group('sessions')]
[no-exit-message]
[positional-arguments]
top VIEW="":
    @bash ../scripts/sbx/top.sh "{{ NAME }}" "$@"

# sbx template load reads a tar file. A named pipe streams the image into it, so no 17 GB tar
# lands on disk. docker image save refuses a pipe as -o, but writes to one on stdout. The base
# image is the default of Dockerfile.sbx: the local devcontainer-agent:latest.

# Build the sbx template from Dockerfile.sbx and load it into Docker Sandboxes.
[group('setup')]
build:
    #!/usr/bin/env bash
    set -euo pipefail
    docker build --tag "{{ IMAGE }}" --file ../Dockerfile.sbx ..
    fifo="$(mktemp -u)"
    mkfifo "$fifo"
    docker image save "{{ IMAGE }}" > "$fifo" &
    writer=$!
    # When sbx fails before it opens the pipe, the writer stays blocked in its open of the pipe.
    trap 'kill "$writer" 2>/dev/null || true; rm -f "$fifo"' EXIT
    sbx template load "$fifo"
    wait "$writer"
    echo "Run: just sbx run claude <folder>"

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

# Fill the shared folders of the kit from the devcontainer and from config/.
[group('setup')]
seed: create
    @bash ../scripts/sbx/seed.sh "{{ NAME }}" "{{ CONTAINER }}"

# A tool on the Mac reads the sessions of the sandbox below this folder, as below a home folder.
# `create` makes the links. Run this after a change of the kit.

# Link the shared folders of the kit below one folder on the Mac, and print that folder.
[group('setup')]
home:
    @bash ../scripts/sbx/home.sh "{{ NAME }}"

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

# Herdr reaches the sandbox through scripts/sbx/herdr.sh, which does not start a stopped sandbox.
# The machine has the name `sbx`. A machine that was added with `sbx exec` as its command starts
# the sandbox again after each stop: remove it first with `hc machine rm sbx`.

# Add the sandbox to the machines of the Herdr on the Mac.
[group('setup')]
herdr-add:
    hc machine add --via '{{ ROOT }}/scripts/sbx/herdr.sh {{ NAME }} sh -c' --name sbx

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
    @bash ../scripts/sbx/backup.sh backup "{{ NAME }}"

# List the backup snapshots.
[group('backup')]
backups:
    @bash ../scripts/sbx/backup.sh snapshots

# FOLDER is a path below the home of the sandbox, such as .claude or .config/gh, or `all`. For
# a sandbox that runs, it lists the agent sessions, asks, and stops the sandbox. It starts the
# sandbox again after the restore.

# Restore a shared folder of the kit, or all of them, from a backup snapshot.
[group('backup')]
[no-exit-message]
[positional-arguments]
restore FOLDER SNAPSHOT="latest":
    @bash ../scripts/sbx/backup.sh restore "{{ NAME }}" "$@"

# Verify the backup repository.
[group('backup')]
backup-check:
    @bash ../scripts/sbx/backup.sh check

# `sbx df` is the disk that Docker Sandboxes uses on the Mac, for the templates and the
# sandboxes. The other lines are the disks of the sandbox, and the Docker in it. `sbx exec`
# starts a stopped sandbox, so both recipes do.

# Show the disk use of Docker Sandboxes on the Mac, of the sandbox, and of the Docker in it.
[group('maintenance')]
disk-usage:
    @sbx df
    @sbx exec "{{ NAME }}" sh -c 'df -h / /var/lib/docker && docker system df'

# Safe: keeps the volumes and the images in use. The templates on the Mac are not in it, see
# "Measured cost" in docs/sandboxes/template.md.

# Remove stopped containers, unused networks, dangling images and build cache of the Docker in the sandbox.
[group('maintenance')]
prune:
    sbx exec "{{ NAME }}" docker system prune -f

# The report names accounts and hosts, so it lands in docs/host/, which is gitignored. The script
# goes in as the bash -c argument.

# Write a Markdown overview of the access that glab, gh, aws, az, oci and SSH have in the sandbox.
[group('maintenance')]
access-overview:
    @mkdir -p ../docs/host && sbx exec "{{ NAME }}" bash -c "$(cat ../scripts/sbx/access-overview.sh)" > ../docs/host/access-overview-sbx.md && echo "wrote docs/host/access-overview-sbx.md"

# The recipes below use the cloud of Docker Sandboxes, `sbx --cloud`. A cloud sandbox has no
# folder of the Mac, so no repository and no agent login, and it costs money while it runs. See
# docs/sandboxes/cloud.md.

# docker sends only the layers that the registry does not have, so a push that stops goes on at
# the next run. A push to a repository that does not exist creates it with the default visibility
# of the account, which can be public: create the repository as private first.

# The cloud takes an image of at most 3 GiB compressed. So the cloud template builds
# Dockerfile.agent on the python image, without the large tools of Dockerfile.extras, and then
# Dockerfile.sbx on that. The python image is the local one, or the one of GHCR when Docker has none.

# The size check: docker shows no compressed size, so the recipe first pushes the template as the
# size-check tag of the same repository and adds up the compressed layer sizes of that manifest.
# Above 2.9 GiB it stops, and the real tag stays as it was. The margin is for the packages that
# a rebuild resolves again, such as the conda dependencies, and for a stale python image of GHCR,
# which is above 5 GiB. Below the limit, the push of the real tag sends only the manifest.

# Build the cloud template and push it to the registry of SBX_CLOUD_IMAGE, for `cloud-create`.
[group('cloud')]
cloud-image:
    #!/usr/bin/env bash
    set -euo pipefail
    if [[ -z "{{ CLOUD_IMAGE }}" ]]; then
        echo "Set SBX_CLOUD_IMAGE in .env. See docs/sandboxes/cloud.md." >&2
        exit 1
    fi
    docker build --build-arg BASE_IMAGE="{{ CLOUD_BASE }}" \
        --tag "{{ CLOUD_AGENT }}" --file ../Dockerfile.agent ..
    docker build --build-arg BASE_IMAGE="{{ CLOUD_AGENT }}" \
        --tag "{{ CLOUD_IMAGE }}" --file ../Dockerfile.sbx ..
    ref="{{ CLOUD_IMAGE }}"
    repo="$ref"
    if [[ "${ref##*/}" == *:* ]]; then repo="${ref%:*}"; fi
    docker tag "$ref" "$repo:size-check"
    docker push "$repo:size-check"
    bytes="$(docker buildx imagetools inspect --raw "$repo:size-check" | jq -e '[.layers[].size] | add')"
    docker image rm "$repo:size-check" >/dev/null
    gib="$(awk -v b="$bytes" 'BEGIN { printf "%.2f", b / 1073741824 }')"
    if (( bytes > 3113851289 )); then
        echo "The template is $gib GiB compressed, above 2.9 GiB, so $ref is not pushed." >&2
        echo "See the size section of docs/sandboxes/cloud.md." >&2
        exit 1
    fi
    echo "The template is $gib GiB compressed."
    docker push "$ref"
    echo "Run: just sbx cloud-create <name> [folder]"

# FOLDER is in a git repository on the Mac. See the header of cloud.sh for what travels.

# Create a cloud sandbox from the image, and take the repository of FOLDER to it.
[group('cloud')]
[no-cd]
[no-exit-message]
[positional-arguments]
cloud-create NAME FOLDER="":
    @bash "{{ source_directory() }}/../scripts/sbx/cloud.sh" create "$1" "{{ CLOUD_IMAGE }}" "${2:-}"

# The cloud sandbox gets the name of the local one. `sbx move` asks first, because the folders
# of the Mac do not travel. The local sandbox stays: start it again with `just sbx start`.

# Move the disk of the sandbox to the cloud, and take the repository of FOLDER to it.
[group('cloud')]
[no-cd]
[no-exit-message]
[positional-arguments]
to-cloud FOLDER="":
    @bash "{{ source_directory() }}/../scripts/sbx/cloud.sh" move "{{ NAME }}" "${1:-}"

# The new sandbox has no kit and no folders of the mount list, and the cloud sandbox stops.

# Move the disk of a cloud sandbox to a new local sandbox, moved-<name>.
[group('cloud')]
to-local CLOUD_NAME:
    sbx move "{{ CLOUD_NAME }}" --to local

# Take the repository of FOLDER to a cloud sandbox, at /home/agent/workspace.
[group('cloud')]
[no-cd]
[no-exit-message]
[positional-arguments]
cloud-push CLOUD_NAME FOLDER:
    @bash "{{ source_directory() }}/../scripts/sbx/cloud.sh" push "$1" "$2"

# Fetch the branches of a cloud sandbox into the repository of FOLDER, as cloud-<name>/<branch>.
[group('cloud')]
[no-cd]
[no-exit-message]
[positional-arguments]
cloud-fetch CLOUD_NAME FOLDER:
    @bash "{{ source_directory() }}/../scripts/sbx/cloud.sh" fetch "$1" "$2"

# List the cloud sandboxes.
[group('cloud')]
cloud-ls:
    @sbx --cloud ls

# Open a terminal in a cloud sandbox. A stopped one starts first.
[group('cloud')]
cloud-attach CLOUD_NAME:
    sbx --cloud attach "{{ CLOUD_NAME }}"

# EXTEND is a time with a plus sign, such as +2h. The end is at most 24 hours after the create.

# Show the time that a cloud sandbox has left, or extend it.
[group('cloud')]
cloud-ttl CLOUD_NAME EXTEND="":
    sbx --cloud ttl {{ EXTEND }} "{{ CLOUD_NAME }}"

# sbx asks first: the disk of a cloud sandbox is gone after this. Run `cloud-fetch` before it.

# Remove a cloud sandbox.
[group('cloud')]
cloud-rm CLOUD_NAME:
    sbx --cloud rm "{{ CLOUD_NAME }}"
