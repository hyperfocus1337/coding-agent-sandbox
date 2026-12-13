#!/usr/bin/env bash
# The projects of a sandbox, the folder on the Mac that a project name means, and the mounts.
#
# Usage: projects.sh [<target>]
#        projects.sh --mount <target>
#        projects.sh --table <sandbox>
#        projects.sh --group <sandbox>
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
# --mount prints the name that the mount recipes of the devcontainer take in the place of the
# folder: its path below /workspaces, such as groups/acme/renovate. `cbx rename` gives it to
# `just rename-project`.
#
# --table compares the mounts of the override with the folders that the sandbox mounts, as
# scripts/projects/table.sh does for the devcontainer. --group prints each mount as a heading,
# with its project keys below. The states:
#   mounted   in the override and in the sandbox
#   pending   in the override, not in the sandbox: a new sandbox mounts it
#   missing   the folder on the Mac is gone
#   unlisted  in the sandbox, not in the override
# Without a sandbox, each mount whose folder exists shows as pending. REPOS counts the repos on
# the Mac, so a pending mount has its count too.
#
# shortcut: a name with a subfolder, such as renovate/src, is refused, where resolve.sh of the
# devcontainer resolves it. Give the path of the subfolder. Add the form when a caller needs it.
#
# The repository is the main checkout, as in create.sh: the override is only there.
#
# Run via: just sbx projects [--table | --group], just sbx resolve-project <target>,
# just sbx mount-path <target>
set -euo pipefail

PROG="$(basename "$0" .sh)"
git_dir="$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --path-format=absolute --git-common-dir)"
# shellcheck source-path=SCRIPTDIR/../projects
. "$(dirname "$git_dir")/scripts/projects/lib.sh"

mode=""
case "${1-}" in
  --mount | --table | --group)
    mode="$1"
    shift
    ;;
esac
if (($# > 1)) || [[ -n "$mode" && $# -ne 1 ]]; then
  echo "usage: $PROG [<target>] | --mount <target> | --table <sandbox> | --group <sandbox>" >&2
  exit 2
fi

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
# path below /workspaces as the key. `paths` holds that path for each project.
projects=""
mounts=""
paths=""
while IFS= read -r line; do
  source="$(from_compose_path "$(line_source "$line")")"
  dest="$(line_dest "$line")"
  mounts+="$dest"$'\t'"$source"$'\n'
  [[ -d "$source" ]] || continue
  if [[ "$dest" == groups/* ]]; then
    while IFS= read -r repo; do
      projects+="${dest#groups/}/${repo#"$source"/}"$'\t'"$repo"$'\n'
      paths+="$dest/${repo#"$source"/}"$'\n'
    done < <(walk "$source" 1)
  else
    projects+="${dest#projects/}"$'\t'"$source"$'\n'
    paths+="$dest"$'\n'
  fi
done < <([[ ! -f "$OVERRIDE" ]] || all_mounts)

if [[ -z "$mode" && $# -eq 0 ]]; then
  printf '%s' "$projects" | cut -f1 | sort
  exit
fi

# --- The mounts ---

if [[ "$mode" == --table || "$mode" == --group ]]; then
  # Shown in place of the home folder. Quoted, since a bare ~ in a substitution expands to $HOME
  tilde="~"
  # The folders that the sandbox mounts at their host path: a mount of the kit has another
  # path there, and a read-only mount is not a project. Empty when the sandbox does not exist.
  mounted="$(sbx ls --format json 2>/dev/null | jq -r --arg name "$1" '
    .[] | select(.name == $name) | .mounts[] | split(":") | select(.[0] == .[-1]) | .[0]' 2>/dev/null || true)"
  rows=""
  sources=""
  while IFS=$'\t' read -r dest source; do
    # The text ends in an empty line, which has no mount
    [[ -n "$dest" ]] || continue
    sources+="$source"$'\n'
    repos=-
    if [[ ! -d "$source" ]]; then
      state=missing
    else
      state=pending
      ! grep -qxF "$source" <<<"$mounted" || state=mounted
      repos="$(awk -v d="$dest" '$0 == d || index($0, d "/") == 1 { n++ } END { print n + 0 }' <<<"$paths")"
    fi
    rows+="${dest%%/*}"$'\t'"${dest#*/}"$'\t'"$state"$'\t'"$repos"$'\t'"${source/#"$HOME"/$tilde}"$'\n'
  done <<<"$mounts"
  # A folder of the sandbox that no mount line has, such as this repository when no mount holds it
  while IFS= read -r source; do
    [[ -n "$source" ]] || continue
    grep -qxF "$source" <<<"$sources" ||
      rows+=folders$'\t'"${source##*/}"$'\t'unlisted$'\t'-$'\t'"${source/#"$HOME"/$tilde}"$'\n'
  done <<<"$mounted"
  [[ "$mode" == --group ]] || mode=""
  print_mounts "$mode" "$rows" "$paths"
  exit
fi

# --- The folder of a target ---

resolve() {
  local target="${1%/}" key folder dest source
  local keys=() folders=()
  if [[ "$target" == /* ]]; then
    while IFS=$'\t' read -r _ source; do
      # The text ends in an empty line, which has no folder
      if [[ -n "$source" && -d "$target" && "$target/" == "$source/"* ]]; then
        printf '%s\n' "$target"
        return
      fi
    done <<<"$mounts"
    echo "$PROG: no mount of the sandbox holds the folder '$target'" >&2
    return 1
  fi

  while IFS=$'\t' read -r key folder; do
    if [[ "$key" == "$target" ]]; then
      printf '%s\n' "$folder"
      return
    fi
    # The quotes make the target a literal string, so a glob character matches only itself
    if [[ "$key" == */"$target" ]]; then
      keys+=("$key")
      folders+=("$folder")
    fi
  done <<<"$projects"
  if ((${#keys[@]} == 1)); then
    printf '%s\n' "${folders[0]}"
    return
  elif ((${#keys[@]} > 1)); then
    echo "$PROG: '$target' matches more than one project:" >&2
    printf '  %s\n' "${keys[@]}" >&2
    echo "Type more of the path, for example '${keys[0]}'." >&2
    return 1
  fi
  while IFS=$'\t' read -r dest source; do
    if [[ "$dest" == "groups/$target" ]]; then
      printf '%s\n' "$source"
      return
    fi
  done <<<"$mounts"

  echo "$PROG: '$target' is not a project of the sandbox" >&2
  # The backticks quote a command for the reader
  # shellcheck disable=SC2016
  echo 'Run `cbx projects` to see the projects.' >&2
  return 1
}

folder="$(resolve "$1")" || exit 1
if [[ "$mode" != --mount ]]; then
  printf '%s\n' "$folder"
  exit
fi
while IFS=$'\t' read -r dest source; do
  if [[ -n "$source" && "$folder/" == "$source/"* ]]; then
    printf '%s\n' "$dest${folder#"$source"}"
    exit
  fi
done <<<"$mounts"
exit 1
