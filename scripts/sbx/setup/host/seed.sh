#!/usr/bin/env bash
# Write the files of config/ and the direnv config into the shared folders of the agent-state kit.
#
# Usage: seed.sh <name>
#
# The logins and the history of the agents are not in config/: log in to each agent in the
# sandbox one time, and the shared folders keep the login.
#   - config/.gitconfig, with the git identity, goes to ~/.config/git/gitconfig. The ~/.gitconfig
#     of the sandbox includes it: see git-config.sh, which the create runs.
#   - ~/.ssh gets config/.ssh/config and the public keys of SBX_SSH_KEYS (.env), and the folder
#     of each ControlPath in that config.
#   - ~/.config/herdr-core gets config/herdr-core/config.toml, the settings of herdr-core.
#   - direnv approves each .envrc below the folders of the sandbox.
# Each run writes these files again. The GitHub token is in the sbx secret store, which this does
# not write: see docs/sandboxes/folders.md#github-token.
#
# config/ is the one of the main checkout, also when this script runs from a git worktree: its
# files are not in git.
#
# Run via: just sbx seed
set -euo pipefail

PROG="$(basename "$0" .sh)"
name="${1?usage: $PROG <name>}"

git_dir="$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --path-format=absolute --git-common-dir)"
root="$(dirname "$git_dir")"
# shellcheck source-path=SCRIPTDIR/../projects
. "$root/scripts/projects/lib.sh"
mounts="$(sbx inspect "$name" --format json | jq '.mounts')"

# The folder on the Mac of a path below /home/agent
dir() {
  jq -er --arg path "/home/agent/$1" '.[$path]' <<<"$mounts" && return
  echo "The sandbox has no mount at ~/$1. Remove it, and the next run creates it again" >&2
  echo "with the current kit: sbx rm $name" >&2
  return 1
}
git="$(dir .config/git)"
ssh="$(dir .ssh)"

# --- direnv ---

# The folders are the ones of create.sh: this repository, and the sources of the group and
# project mounts of the mount list.
if direnv="$(jq -er '.["/home/agent/.config/direnv"]' <<<"$mounts")"; then
  prefixes=("$root")
  while IFS= read -r line; do
    prefixes+=("$(expand_home "$(line_source "$line")")")
  done < <([[ ! -f "$MOUNTS" ]] || all_mounts)
  printf '# Written by the seed of the sandbox. direnv approves each .envrc below these folders.\n[whitelist]\nprefix = %s\n' \
    "$(jq -cn '$ARGS.positional' --args "${prefixes[@]}")" >"$direnv/direnv.toml"
  echo "Wrote the direnv config."
fi

# --- Git identity, SSH files and herdr-core settings, from config/ ---

if [[ -f "$root/config/.gitconfig" ]]; then
  cp "$root/config/.gitconfig" "$git/gitconfig"
  echo "Copied config/.gitconfig."
fi

if herdr="$(jq -er '.["/home/agent/.config/herdr-core"]' <<<"$mounts")"; then
  cp "$root/config/herdr-core/config.toml" "$herdr/"
  echo "Copied config/herdr-core/config.toml."
fi

if [[ -f "$root/config/.ssh/config" ]]; then
  cp "$root/config/.ssh/config" "$ssh/"
  echo "Copied config/.ssh/config."
  # ssh does not make the folder of a ControlPath, and each login to a host with one fails without
  # it. shortcut: only a ControlPath below ~/.ssh, upgrade when a config has one in another folder.
  sed -n 's|^[[:space:]]*ControlPath[[:space:]]\{1,\}~/\.ssh/\(.*\)/[^/]*$|\1|p' "$ssh/config" |
    while read -r dir; do mkdir -p "$ssh/$dir"; done
fi
for key in ${SBX_SSH_KEYS:-}; do
  case "$key" in /*) ;; *) key="$HOME/.ssh/$key" ;; esac
  if [[ -f "$key.pub" ]]; then
    cp "$key.pub" "$ssh/"
    echo "Copied $key.pub."
  else
    echo "No $key.pub. Make it with: ssh-keygen -y -f $key > $key.pub" >&2
  fi
done
