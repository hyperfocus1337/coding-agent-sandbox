#!/usr/bin/env bash
# Link the shared folders of the agent-state kit below one folder on the Mac, and print it.
#
# Usage: home.sh <name>
#
# sbx keeps each shared folder of the kit in a folder on the Mac with a hash as its name. A
# tool on the Mac that reads the sessions of the sandbox, such as a session list, looks for
# them below a home folder: ~/.claude/projects, ~/.codex/sessions. So this makes a folder with
# a link for each shared folder, at its path below the home of the sandbox. Such a tool then
# reads the sessions with this folder as its HOME, also while the sandbox is stopped.
#
# The folder is ~/.local/state/coding-agent-sandbox/home, or SANDBOX_HOME_LINKS. All sandboxes
# with the kit share the folders, so they share the links.
# shortcut: a link stays when the kit loses its folder, remove the folder of the links then.
#
# Run via: just sbx home
set -euo pipefail

name="${1?usage: home.sh <name>}"
home="${SANDBOX_HOME_LINKS:-$HOME/.local/state/coding-agent-sandbox/home}"

sbx inspect "$name" --format json |
  jq -r '.mounts | to_entries[] | select(.key | startswith("/home/agent/"))
    | "\(.key | ltrimstr("/home/agent/"))\t\(.value)"' |
  while IFS=$'\t' read -r path dir; do
    mkdir -p "$(dirname "$home/$path")"
    ln -sfn "$dir" "$home/$path"
  done
echo "$home"
