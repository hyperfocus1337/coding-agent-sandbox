#!/usr/bin/env bash
# Rename a mount, or a repo inside a group mount, on the host and in /workspaces.
#
# Usage: rename.sh <old> <new>
#
# <old> is below /workspaces, the way `just resolve-project` prints it. <new> is one
# directory name, not a path: the directory keeps its parent.
#
# Two cases:
#   a mount (groups/acme, projects/chezmoi)   moves the host dir and rewrites the mount
#       line. Renaming only one of the two leaves the other pointing at a name that is
#       gone, and docker recreates a mount whose source is missing as an empty dir on
#       the host. Applying it is the caller's job, with `just up`.
#   a path inside a mount (groups/acme/renovate)   moves the host dir only. The mount
#       shows the new name at once, so this exits 4: done, and no restart needed.
#
# Exits 2 on a bad name, and 1 when <old> is not in a mount, the new mount name is
# already taken, or the directories are not in the state a rename needs. Nothing is
# moved or rewritten in any of those cases.
#
# Run from the repository root via: just rename-project <old> <new>
set -euo pipefail

PROG="$(basename "$0" .sh)"
# shellcheck source-path=SCRIPTDIR
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

old="${1?usage: $PROG <old> <new>}"
new="${2?usage: $PROG <old> <new>}"
old="${old#/workspaces/}"
old="${old%/}"

# --- Check the names ---

# A path would move the repo to another parent, which is not what a rename does
if [[ -z "$new" || "$new" == */* || "$new" == "." || "$new" == ".." ]]; then
  echo "$PROG: the new name must be one directory name, not a path: '$new'" >&2
  exit 2
fi
line="$(find_mount "$old")"
dest="$(line_dest "$line")"
src="$(line_source "$line")"
whole_mount=false
[[ "$old" == "$dest" ]] && whole_mount=true
if [[ "$whole_mount" == true ]]; then
  new_dest="$(dirname "$dest")/$new"
  if [[ -n "$(mount_lines "$new_dest")" ]]; then
    echo "$PROG: '$new_dest' is already mounted, so it cannot be the new name" >&2
    exit 1
  fi
fi

# --- Check the directories ---

dir="$(from_compose_path "$src")${old#"$dest"}"
new_dir="$(dirname "$dir")/$new"
if [[ ! -d "$dir" ]]; then
  echo "$PROG: $dir is not a directory, so there is nothing to rename" >&2
  exit 1
fi
if [[ -e "$new_dir" ]]; then
  echo "$PROG: $new_dir already exists" >&2
  exit 1
fi

# --- Rename ---

mv -- "$dir" "$new_dir"
if [[ "$whole_mount" == false ]]; then
  echo "renamed: $old -> $(dirname "$old")/$new"
  echo "The mount shows the new name at once, so no restart is needed."
  exit 4
fi
# The mount points at a path that is gone now, so the rewrite cannot be skipped. Only
# the source and the destination change, so the consistency flag is carried over.
replace_line "$line" "$(mount_line "$(dirname "$src")/$new" "$new_dest" "$(line_flag "$line")")"
echo "renamed: $old -> $new_dest"
echo "Run \`just up\` to apply it, which recreates the container and kills whatever runs inside."
