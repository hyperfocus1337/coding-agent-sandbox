#!/usr/bin/env bash
# Create the sandbox of the sbx recipes, when it does not exist.
#
# Usage: create.sh <name> <image>
#
# sbx accepts the template, the kit and the folders only when it creates a sandbox. The folders
# are the group and project mounts of the compose override, at the same /workspaces paths as in
# the devcontainer, so the settings and the history of the agents name the same paths in both.
# sbx mounts the first folder at its host path, and that folder is this repository.
#
# The repository is the main checkout, also when this script runs from a git worktree: sbx
# finds the shared folders of the kit by the absolute path of the kit folder, and the compose
# override is only in the main checkout.
#
# mise trusts each mise.toml below /workspaces, as in the devcontainer. The agent is `shell`:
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

folders=("$root")
while IFS= read -r line; do
  folders+=("$(from_compose_path "$(line_source "$line")"):/workspaces/$(line_dest "$line")")
done < <([[ ! -f "$OVERRIDE" ]] || all_mounts)

sbx create --pull never --template "$image" --kit "$root/sbx/kits/agent-state" \
  --name "$name" -e MISE_TRUSTED_CONFIG_PATHS=/workspaces shell "${folders[@]}"
