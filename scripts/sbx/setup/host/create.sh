#!/usr/bin/env bash
# Create the sandbox of the sbx recipes, when it does not exist.
#
# Usage: create.sh <name> <image> <local image> [--no-config]
#
# The image is the template. The local image is the one that `just sbx build` loads into sbx, and
# sbx takes it as it is. Each other image is in a registry: docker reads the digest that its tag
# has now, and sbx pulls that digest when it does not have it. So a new sandbox gets the newest
# template of the registry, and a later push does not change what this create takes. sbx pulls a
# private image with a registry secret, see docs/sandboxes/template.md.
#
# The template of the sandbox goes into ~/.local/state/coding-agent-sandbox/template/<name>, as
# the image and its digest, or the image alone for the local one. outdated.sh reads it, because
# `sbx inspect` shows the image that sbx made from the template and the kit, not the template.
#
# sbx accepts the template, the kit and the folders only when it creates a sandbox. The folders
# are the sources of the group and project mounts of the mount list. sbx mounts each one at
# its host path, so a path in the sandbox is the path on the Mac, and the history of an agent
# names the same paths on both. The first folder is the main workspace of the sandbox: the mount
# that holds this repository, or this repository when no mount holds it.
#
# The repository is the main checkout, also when this script runs from a git worktree: sbx
# finds the shared folders of the kit by the absolute path of the kit folder, and the mount
# list is only in the main checkout.
#
# mise trusts each mise.toml below the folders. NODE_OPTIONS and PI_OAUTH_CALLBACK_HOST are the
# values that the devcontainer has: a published port of a sandbox does not reach a callback
# server that listens only on 127.0.0.1.
#
# The sandbox also gets these folders:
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
# A new sandbox has a new disk, so agent-config.sh then applies the agent config again: the
# chezmoi source in the coding-agent-config repository next to this one. A failure warns, and
# the sandbox stays. Not with --no-config, which `just sbx seed` gives: the apply would fill the
# shared folders, and the seed fills only an empty folder.
#
# The agent is `shell`:
# the kit of the stock `claude` agent writes ~/.claude/settings.json again at each create, and
# that file is in a shared folder.
#
# Run via: just sbx create
set -euo pipefail

PROG="$(basename "$0" .sh)"
usage="usage: $PROG <name> <image> <local image> [--no-config]"
name="${1?$usage}"
image="${2?$usage}"
local_image="${3?$usage}"

# A failed `sbx ls` does not mean that the sandbox is missing. Without the Docker sign-in, sbx
# refuses each command, and the create below would wait for a sign-in in each terminal.
sandboxes="$(sbx ls --format json)"
if jq -e --arg name "$name" 'any(.name == $name)' <<<"$sandboxes" >/dev/null; then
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
done < <([[ ! -f "$MOUNTS" ]] || all_mounts)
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

template="$image"
pull=never
record="$image"
if [[ "$image" != "$local_image" ]]; then
  # shellcheck source-path=SCRIPTDIR
  . "$root/scripts/sbx/setup/host/template.sh"
  template="$(pin_template "$image")"
  pull=missing
  record="$image ${template##*@}"
fi

sbx create --pull "$pull" --template "$template" --kit "$root/sbx/kits/agent-state" \
  --name "$name" -e "MISE_TRUSTED_CONFIG_PATHS=$(
    IFS=:
    printf '%s' "${folders[*]}"
  )" \
  -e NODE_OPTIONS=--max-old-space-size=4096 -e PI_OAUTH_CALLBACK_HOST=0.0.0.0 \
  shell "${folders[@]}" "${others[@]}"
mkdir -p "$HOME/.local/state/coding-agent-sandbox/template"
echo "$record" >"$HOME/.local/state/coding-agent-sandbox/template/$name"
sbx exec "$name" bash "$root/scripts/sbx/setup/sandbox/git-config.sh"
bash "$root/scripts/sbx/setup/host/home.sh" "$name" >/dev/null
[[ "${4:-}" != --no-config ]] || exit 0
config="$(dirname "$root")/coding-agent-config"
if ! sbx exec "$name" bash "$root/scripts/sbx/setup/sandbox/agent-config.sh" "$config"; then
  echo "Warning: the agent config is not complete in the sandbox $name." >&2
  echo "Apply the rest with: SBX_NAME=$name just --justfile $config/Justfile chezmoi-sandbox" >&2
fi
