#!/usr/bin/env bash
# The projects of a sandbox, and the folder on the Mac that a project name means.
#
# Usage: projects.sh [<target>]
#
# The projects are those of the devcontainer, with the same keys: the git repos in the group
# mounts of the compose override, such as acme/renovate, and the project mounts, such as chezmoi.
# A sandbox mounts each of these folders at its host path, so a project is a folder on the Mac
# and the walk runs there. The override is the source, not `sbx ls`, which takes a second: a mount
# that was added after the sandbox was created is listed, and run.sh refuses it.
#
# Without <target>, prints one key per line, sorted.
#
# With <target>, prints the folder that it names:
#   - An absolute path of a folder in a mount: the folder itself.
#   - A key, or the end of one, such as renovate: the folder of that project. A key that is
#     equal to the target wins. Two projects with the same end are an error that lists both.
#   - The name of a group, such as acme: the folder of the group.
# Exits 1 when the target names no folder.
#
# shortcut: a name with a subfolder, such as renovate/src, is refused, where resolve.sh of the
# devcontainer resolves it. Give the path of the subfolder. Add the form when a caller needs it.
#
# The repository is the main checkout, as in create.sh: the override is only there.
#
# Run via: just sbx projects, just sbx resolve-project <target>
set -euo pipefail

PROG="$(basename "$0" .sh)"
git_dir="$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --path-format=absolute --git-common-dir)"
# shellcheck source-path=SCRIPTDIR/../projects
. "$(dirname "$git_dir")/scripts/projects/lib.sh"

# The walk of scripts/projects/list.sh: one level at a time, and it stops at a folder that has
# .git, so it never enters a repo.
walk() {
  local d
  for d in "$1"/*/; do
    d="${d%/}"
    [[ -d "$d" ]] || continue
    case "${d##*/}" in node_modules | .venv) continue ;; esac
    if [[ -e "$d/.git" ]]; then
      echo "$d"
    elif (($2 < 4)); then
      walk "$d" $(($2 + 1))
    fi
  done
}

# One line for each project: the key, a tab, the folder. Then the same for each mount, with the
# path below /workspaces as the key.
projects=""
mounts=""
while IFS= read -r line; do
  source="$(from_compose_path "$(line_source "$line")")"
  dest="$(line_dest "$line")"
  mounts+="$dest"$'\t'"$source"$'\n'
  [[ -d "$source" ]] || continue
  if [[ "$dest" == groups/* ]]; then
    while IFS= read -r repo; do
      projects+="${dest#groups/}/${repo#"$source"/}"$'\t'"$repo"$'\n'
    done < <(walk "$source" 1)
  else
    projects+="${dest#projects/}"$'\t'"$source"$'\n'
  fi
done < <([[ ! -f "$OVERRIDE" ]] || all_mounts)

if (($# == 0)); then
  printf '%s' "$projects" | cut -f1 | sort
  exit
fi

target="${1%/}"
if [[ "$target" == /* ]]; then
  while IFS=$'\t' read -r _ source; do
    # The text ends in an empty line, which has no folder
    if [[ -n "$source" && -d "$target" && "$target/" == "$source/"* ]]; then
      printf '%s\n' "$target"
      exit
    fi
  done <<<"$mounts"
  echo "$PROG: no mount of the sandbox holds the folder '$target'" >&2
  exit 1
fi

keys=()
folders=()
while IFS=$'\t' read -r key folder; do
  if [[ "$key" == "$target" ]]; then
    printf '%s\n' "$folder"
    exit
  fi
  # The quotes make the target a literal string, so a glob character matches only itself
  if [[ "$key" == */"$target" ]]; then
    keys+=("$key")
    folders+=("$folder")
  fi
done <<<"$projects"
if ((${#keys[@]} == 1)); then
  printf '%s\n' "${folders[0]}"
  exit
elif ((${#keys[@]} > 1)); then
  echo "$PROG: '$target' matches more than one project:" >&2
  printf '  %s\n' "${keys[@]}" >&2
  echo "Type more of the path, for example '${keys[0]}'." >&2
  exit 1
fi
while IFS=$'\t' read -r dest source; do
  if [[ "$dest" == "groups/$target" ]]; then
    printf '%s\n' "$source"
    exit
  fi
done <<<"$mounts"

echo "$PROG: '$target' is not a project of the sandbox" >&2
# The backticks quote a command for the reader
# shellcheck disable=SC2016
echo 'Run `cbx projects` to see the projects.' >&2
exit 1
