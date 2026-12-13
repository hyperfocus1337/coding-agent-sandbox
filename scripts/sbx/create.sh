#!/usr/bin/env bash
# Create the sandbox of the sbx recipes, when it does not exist.
#
# Usage: create.sh <name> <image>
#
# sbx accepts the template, the kit and the folders only when it creates a sandbox. The folders
# are the sources of the group and project mounts of the compose override. sbx mounts each one at
# its host path, so a path in the sandbox is the path on the Mac, and the history of an agent
# names the same paths on both. The first folder is the main workspace of the sandbox: the mount
# that holds this repository, or this repository when no mount holds it.
#
# The repository is the main checkout, also when this script runs from a git worktree: sbx
# finds the shared folders of the kit by the absolute path of the kit folder, and the compose
# override is only in the main checkout.
#
# mise trusts each mise.toml below the folders, as it does below /workspaces in the devcontainer.
# NODE_OPTIONS and PI_OAUTH_CALLBACK_HOST are the values of .devcontainer/docker-compose.yml: a
# published port of a sandbox, as one of the devcontainer, does not reach a callback server that
# listens only on 127.0.0.1.
#
# The sandbox also gets the other folders that the compose override gives the devcontainer:
#   - The temp folder of the macOS user and the clipboard folder of Raycast, read-only. The
#     terminal pastes the path of a pasted image, which is in one of them.
#   - ~/.local/state/agent-changes, where the track-session-changes hook of coding-agent-config
#     writes the files that each session changed. A path in the sandbox is the path on the Mac,
#     so the sandbox writes into the folder of the host sessions, not into containers/<name>.
#
# After the create, git-config.sh moves the git settings that sbx wrote into a shared folder to
# the ~/.gitconfig of the sandbox, with the include of the git identity.
#
# home.sh then links the shared folders of the kit below one folder on the Mac, for the tools
# that read the sessions of the sandbox there.
#
# The agent is `shell`:
# the kit of the stock `claude` agent writes ~/.claude/settings.json again at each create, and
# that file is in a shared folder.
#
# Run via: just sbx create
set -euo pipefail

PROG="$(basename "$0" .sh)"
name="${1?usage: $PROG <name> <image>}"
image="${2?usage: $PROG <name> <image>}"

if sbx ls --format json | jq -e --arg name "$name" 'any(.name == $name)' >/dev/null; then
  exit 0
fi

git_dir="$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --path-format=absolute --git-common-dir)"
root="$(dirname "$git_dir")"
# shellcheck source-path=SCRIPTDIR/../projects
. "$root/scripts/projects/lib.sh"

first="$root"
rest=()
while IFS= read -r line; do
  folder="$(from_compose_path "$(line_source "$line")")"
  if [[ "$root/" == "$folder/"* ]]; then
    first="$folder"
  else
    rest+=("$folder")
  fi
done < <([[ ! -f "$OVERRIDE" ]] || all_mounts)
# bash 3.2 of macOS fails on an empty array with `set -u`.
folders=("$first" ${rest[@]+"${rest[@]}"})

# The target is the path as the terminal pastes it: sbx mounts a folder at its physical path
# without it, and the temp folder is behind the symlink /var.
others=()
for folder in "${TMPDIR:-}" "$HOME/Library/Application Support/com.raycast.macos/clipboard"; do
  folder="${folder%/}"
  [[ ! -d "$folder" ]] || others+=("$folder:$folder:ro")
done
mkdir -p "$HOME/.local/state/agent-changes"
others+=("$HOME/.local/state/agent-changes:/home/agent/.local/state/agent-changes")

sbx create --pull never --template "$image" --kit "$root/sbx/kits/agent-state" \
  --name "$name" -e "MISE_TRUSTED_CONFIG_PATHS=$(
    IFS=:
    printf '%s' "${folders[*]}"
  )" \
  -e NODE_OPTIONS=--max-old-space-size=4096 -e PI_OAUTH_CALLBACK_HOST=0.0.0.0 \
  shell "${folders[@]}" "${others[@]}"
sbx exec "$name" bash "$root/scripts/sbx/git-config.sh"
bash "$root/scripts/sbx/home.sh" "$name" >/dev/null
