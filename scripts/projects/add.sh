#!/usr/bin/env bash
# Append a group or project mount to the mount list of the sandbox.
#
# Usage: add.sh [--dry-run] [--group | --project] <path> [consistency]
#
# <path> is a path under ~/Repositories (`acme`, `acme/renovate`) or any absolute path.
# A path under ~/Repositories mounts its org dir as /workspaces/groups/<org>, so every
# repo in the org shows up, also one cloned later. Any other path mounts as
# /workspaces/projects/<name>.
#
# --group and --project name the kind instead. --group refuses a path outside
# ~/Repositories. --project mounts the dir itself as /workspaces/projects/<name>, also a
# repo under ~/Repositories, but not an org dir, which is a group.
#
# Exits 3 when a mount in the mount list already holds the path, which is how `cbx add`
# knows there is nothing left to apply. --dry-run prints what it would mount and changes
# nothing, with the same exit 3, so cbx can skip its question. Applying a new mount is the
# caller's job: a sandbox gets its folders only when it is created.
#
# Run from the repository root via: just add-project [--dry-run] <path> [consistency]
set -euo pipefail

PROG="$(basename "$0" .sh)"
# shellcheck source-path=SCRIPTDIR
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

usage="usage: $PROG [--dry-run] [--group | --project] <path> [consistency]"
dry_run=false
kind=""
while [[ "${1-}" == --* ]]; do
  case "$1" in
    --dry-run) dry_run=true ;;
    --group) kind=group ;;
    --project) kind=project ;;
    *)
      echo "$PROG: unknown flag '$1'" >&2
      echo "$usage" >&2
      exit 2
      ;;
  esac
  shift
done
project="${1?$usage}"
consistency="${2:-delegated}"

# --- Resolve the path ---

# A relative path is under ~/Repositories; an absolute one is taken as given, so
# ~/.local/share/chezmoi mounts from where it lives.
project="${project/#\~/$HOME}"
[[ "$project" == /* ]] || project="$HOME/Repositories/$project"
# `cd` settles `.`, `..` and a trailing slash, and fails when the directory is not
# there. Both matter, because neither is an error at `up` time: docker creates a missing
# bind source as an empty dir on the host, and a source of `~/Repositories/.` mounts the
# whole tree.
resolved="$(cd -- "$project" 2>/dev/null && pwd)" || {
  echo "$PROG: no such directory: $project" >&2
  exit 1
}
project="$resolved"
# The tree itself is every group at once. Only reachable by naming it, or as `.`
# relative to ~/Repositories.
if [[ "$project" == "$HOME/Repositories" ]]; then
  echo "$PROG: $project is the whole repositories tree, not a group" >&2
  exit 2
fi
if [[ "$kind" == group && "$project" != "$HOME"/Repositories/* ]]; then
  echo "$PROG: a group is an org dir under ~/Repositories, so mount $project as a project" >&2
  exit 2
fi
if [[ "$kind" == project && "$(dirname "$project")" == "$HOME/Repositories" ]]; then
  echo "$PROG: $project is an org dir, so mount it as a group" >&2
  exit 2
fi

# --- Check the mounts ---

# A mount that holds the path already shows it, so there is nothing to add. This also
# catches a subdir of a project mount, which mount_dir would mount a second time.
while IFS= read -r line; do
  [[ -n "$line" ]] || continue
  src="$(from_compose_path "$(line_source "$line")")"
  if [[ "$project" == "$src" || "$project" == "$src"/* ]]; then
    echo "already visible through /workspaces/$(line_dest "$line"): $project"
    exit 3
  fi
done <<<"$(all_mounts)"

if [[ "$kind" == project ]]; then
  dir="$project"
  dest="projects/$(basename "$project")"
else
  dir="$(mount_dir "$project")"
  dest="$(mount_dest "$dir")"
fi
# Two dirs with the same name from outside ~/Repositories would share one destination
if [[ -n "$(mount_lines "$dest")" ]]; then
  echo "$PROG: /workspaces/$dest is already mounted from another dir" >&2
  exit 1
fi

# --- Append ---

if [[ "$dry_run" == true ]]; then
  echo "would mount: $dir as /workspaces/$dest"
  exit 0
fi
mount_line "$(to_compose_path "$dir")" "$dest" "$consistency" >>"$MOUNTS"
echo "mounted: $dir as /workspaces/$dest"
echo "Remove the sandbox to apply it: the next start creates it again, with the folder."
