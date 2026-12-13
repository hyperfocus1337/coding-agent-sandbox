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

sbx create --pull never --template "$image" --kit "$root/sbx/kits/agent-state" \
  --name "$name" -e "MISE_TRUSTED_CONFIG_PATHS=$(
    IFS=:
    printf '%s' "${folders[*]}"
  )" \
  shell "${folders[@]}"
