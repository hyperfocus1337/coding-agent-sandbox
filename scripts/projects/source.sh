#!/usr/bin/env bash
# Print the host directory a path in a group or project mount comes from, with ${HOME}
# expanded.
#
# Usage: source.sh <path>
#
# <path> is below /workspaces, the way `just resolve-project` prints it: a mount such as
# groups/mesa or projects/chezmoi, or a path inside one such as groups/mesa/renovate.
# Exits 1 when no mount holds the path.
#
# The source is not always named after the mount: chezmoi is mounted from
# ~/.local/share/chezmoi. So this is what lets a caller show which directory a rename
# moves, before it moves it.
#
# Run from the repository root via: just project-source <path>
set -euo pipefail

PROG="$(basename "$0" .sh)"
# shellcheck source-path=SCRIPTDIR
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

path="${1?usage: $PROG <path>}"
path="${path#/workspaces/}"
path="${path%/}"

line="$(find_mount "$path")"
# What is below the mount, empty for the mount itself
rest="${path#"$(line_dest "$line")"}"
printf '%s%s\n' "$(from_compose_path "$(line_source "$line")")" "$rest"
