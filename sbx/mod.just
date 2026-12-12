# Recipes for Docker Sandboxes (sbx), an experiment next to the devcontainer: `just sbx <recipe>`.
# See docs/guides/docker-sandboxes.md. The recipes run in this folder, except `run`.

# The agent image with the sudo rule of Dockerfile.sbx, as an sbx template. Local only, not
# published.
IMAGE := "coding-agent-sandbox/devcontainer-sbx:local"

# List the sbx recipes (default when running `just sbx` with no recipe).
default:
    @just --justfile "{{ justfile() }}" --list sbx --unsorted

# sbx accepts the template and the kit only when it creates a sandbox. So when a sandbox of this
# agent on this project exists, the recipe starts that one by its name. The kit path is the one
# in the main checkout, also from a git worktree: sbx finds the shared folders of the kit by the
# absolute path of the kit folder. ARGS go to `sbx run`: more folders, or `-- <agent arguments>`.

# Start an agent in a sandbox on a project folder, with the template and the agent-state kit.
[no-cd]
run AGENT PROJECT="." *ARGS: keys
    #!/usr/bin/env bash
    set -euo pipefail
    project="$(cd "{{ PROJECT }}" && pwd)"
    name="$(sbx ls --format json | jq -r --arg agent "{{ AGENT }}" --arg mount "$project:$project" \
        '.[] | select(.agent == $agent and (.mounts | index($mount))) | .name' | head -n 1)"
    if [[ -n "$name" ]]; then
        exec sbx run --name "$name" {{ ARGS }}
    fi
    git_dir="$(git -C "{{ source_directory() }}" rev-parse --path-format=absolute --git-common-dir)"
    exec sbx run --pull never --template "{{ IMAGE }}" \
        --kit "$(dirname "$git_dir")/sbx/kits/agent-state" "{{ AGENT }}" "$project" {{ ARGS }}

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

# Open a fish shell in a sandbox, by the name that `sbx ls` shows.
shell NAME:
    sbx exec -it "{{ NAME }}" fish

# All sandboxes with the agent-state kit share one ~/.ssh folder on the Mac, for the SSH client
# config and the public keys: cp config/.ssh/config ~/.ssh/your-key.pub "$(just sbx ssh-dir)"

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
    echo "No sandbox has the agent-state kit. Create one first: just sbx run <agent> <project>" >&2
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
    echo "Run: just sbx run claude <project-dir>"
