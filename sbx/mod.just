# Recipes for Docker Sandboxes (sbx), an experiment next to the devcontainer: `just sbx <recipe>`.
# See docs/guides/docker-sandboxes.md. The recipes run in this folder, except `run`.

# The agent image with the sudo rule of Dockerfile.sbx, as an sbx template. Local only, not
# published.
IMAGE := "coding-agent-sandbox/devcontainer-sbx:local"

# The sandbox of the recipes. It mounts the folders that the devcontainer mounts. SBX_NAME names
# another sandbox, with the same template, kit and folders: `SBX_NAME=example just sbx run fish`.
NAME := env("SBX_NAME", "coding-agent-sandbox")

# The devcontainer. `seed` copies the agent state from it.
CONTAINER := "coding-agent-sandbox-devcontainer"

# List the sbx recipes (default when running `just sbx` with no recipe).
default:
    @just --justfile "{{ justfile() }}" --list sbx --unsorted

# The recipes with more than a few lines are scripts in scripts/sbx/. Each script explains
# itself in its header comment.

# Create the sandbox, when it does not exist, with the template, the kit and the folders.
create:
    @bash ../scripts/sbx/create.sh "{{ NAME }}" "{{ IMAGE }}"

# positional-arguments: passes each argument as one word, so an agent argument with a space
# stays whole. no-exit-message: "not mounted" is an answer, not a failed recipe. Keep the
# description below it, just takes the last comment line as its `--list` text.
# Start an agent in the sandbox, in a folder that the sandbox mounts (default: this folder).
[no-cd]
[no-exit-message]
[positional-arguments]
run AGENT FOLDER="." *ARGS: keys create
    @bash "{{ source_directory() }}/../scripts/sbx/run.sh" "{{ NAME }}" "$@"

# sbx forwards the SSH agent of the Mac into a sandbox, and a sandbox can use each key in that
# agent. So this loads only the keys that SBX_SSH_KEYS names (.env): file names in ~/.ssh, or
# absolute paths. The agent loses its keys at a restart of the Mac, so `run` does this each time.

# Load the SSH keys for the agents into the SSH agent of the Mac.
keys:
    #!/usr/bin/env bash
    set -euo pipefail
    for key in ${SBX_SSH_KEYS:-}; do
        case "$key" in /*) ;; *) key="$HOME/.ssh/$key" ;; esac
        ssh-add -q --apple-use-keychain "$key"
    done
    if ! ssh-add -l >/dev/null 2>&1; then
        echo "Warning: the SSH agent has no keys, so a sandbox cannot use SSH." >&2
        echo "Set SBX_SSH_KEYS in .env. See docs/guides/docker-sandboxes.md." >&2
    fi

# Fill the shared folders of the kit from the devcontainer and from config/.
seed: create
    @bash ../scripts/sbx/seed.sh "{{ NAME }}" "{{ CONTAINER }}"

# All sandboxes with the agent-state kit share one ~/.ssh folder on the Mac, for the SSH client
# config and the public keys. `seed` fills it.

# Print the folder on the Mac that the sandboxes mount at ~/.ssh.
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

# sbx template load reads a tar file. A named pipe streams the image into it, so no 17 GB tar
# lands on disk. docker image save refuses a pipe as -o, but writes to one on stdout. The base
# image is the default of Dockerfile.sbx: the local devcontainer-agent:latest.

# Build the sbx template from Dockerfile.sbx and load it into Docker Sandboxes.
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
