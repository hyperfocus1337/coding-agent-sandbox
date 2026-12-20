#!/usr/bin/env bash
# Shared helpers for the project mount recipes: add-project, project-source and
# rename-project, and for scripts/sbx/setup/host/projects.sh. Sourced, not run.
#
# The sandbox mounts the folders of the mount list, one line each. A group line names an org
# dir under ~/Repositories, with every repo in it. A project line names one dir from outside
# that tree. These functions are the only readers and writers of that line, so its format is
# defined in mount_line below and nowhere else.
#
# shortcut: a line has the format of the compose override of the devcontainer, where the file
# came from, and the destination below /workspaces is only the key of the mount (groups/<org>
# or projects/<name>): the sandbox mounts each folder at its path on the Mac. Change it to a
# plain list of folders when the coding-agent-container repository no longer reads the format.
#
# Callers set PROG, then source this file next to themselves.

# The file the mounts live in. It is not in git: sbx/mounts.yml.example shows its lines.
MOUNTS="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/sbx/mounts.yml"

# --- The mount line format ---

# One mount line, and the only place the format is written:
#   <indent>- <src>:/workspaces/<dest>[:<consistency>]
# <dest> is groups/<org> or projects/<name>. The flag is optional, so a line that
# carries none stays that way through a rename.
mount_line() {
  local src="$1" dest="$2" flag="${3-}"
  if [[ -n "$flag" ]]; then
    printf '      - %s:/workspaces/%s:%s\n' "$src" "$dest" "$flag"
  else
    printf '      - %s:/workspaces/%s\n' "$src" "$dest"
  fi
}

# The destination of a mount line below /workspaces, such as groups/acme
line_dest() {
  local dest
  dest="$(cut -d: -f2 <<<"$1")"
  printf '%s\n' "${dest#/workspaces/}"
}

# The source path of a mount line, in the ${HOME} form the mount list stores
line_source() {
  sed -E 's/^[[:space:]]*-[[:space:]]*//' <<<"${1%%:*}"
}

# The consistency flag of a mount line, empty when it has none
line_flag() {
  cut -d: -f3- <<<"$1"
}

# --- Paths ---

# Compose expands ${HOME} at up time, so a path inside the home dir is stored in that
# form and the mount list stays portable to a machine with a different home.
# shellcheck disable=SC2016  # ${HOME} is written literally, compose expands it
to_compose_path() {
  case "$1" in
    "$HOME"/*) printf '${HOME}%s\n' "${1#"$HOME"}" ;;
    *) printf '%s\n' "$1" ;;
  esac
}

# The inverse. ${HOME} is expanded by compose, not by the shell, so it has to go before
# a path out of the mount list names anything on disk.
from_compose_path() {
  printf '%s\n' "${1/#\$\{HOME\}/$HOME}"
}

# The mount that holds a host dir: the org dir for a path under ~/Repositories, else the
# dir itself. Takes an absolute path with no trailing slash.
mount_dir() {
  local rest
  case "$1" in
    "$HOME"/Repositories/*)
      rest="${1#"$HOME"/Repositories/}"
      printf '%s\n' "$HOME/Repositories/${rest%%/*}"
      ;;
    *) printf '%s\n' "$1" ;;
  esac
}

# The destination below /workspaces for a dir that mount_dir printed
mount_dest() {
  if [[ "$(dirname "$1")" == "$HOME/Repositories" ]]; then
    printf 'groups/%s\n' "$(basename "$1")"
  else
    printf 'projects/%s\n' "$(basename "$1")"
  fi
}

# --- Lookups ---

# Every group and project mount line
all_mounts() {
  awk -F: '$2 ~ "^/workspaces/(groups|projects)/[^/]+$"' "$MOUNTS"
}

# Every mount line whose destination is this path below /workspaces.
#
# Matched on the destination field, compared whole: it is the name /workspaces shows, it
# is the one field unique per mount, and an exact compare cannot be fooled by a project
# name that contains a regex character.
mount_lines() {
  awk -F: -v want="/workspaces/$1" '$2 == want' "$MOUNTS"
}

# The one mount line that holds a path below /workspaces: groups/acme and
# groups/acme/renovate both find the groups/acme line. Prints it, or fails with a
# message when no mount holds the path, or more than one line mounts it.
find_mount() {
  local path="$1" dest lines
  case "$path" in
    groups/?* | projects/?*)
      dest="$(cut -d/ -f1-2 <<<"$path")"
      lines="$(mount_lines "$dest")"
      ;;
    *) lines="" ;;
  esac
  if [[ -z "$lines" ]]; then
    echo "$PROG: '$path' is not in a group or project mount" >&2
    return 1
  fi
  if [[ "$(grep -c '' <<<"$lines")" -gt 1 ]]; then
    echo "$PROG: '$dest' is mounted more than once in $MOUNTS, so fix that first" >&2
    return 1
  fi
  printf '%s\n' "$lines"
}

# --- The table ---

# Print the mounts as a table, or with --group as one heading per mount with its project
# keys below. scripts/sbx/setup/host/projects.sh calls it.
#
# A row is five fields with a tab between: the dir groups or projects, the name, the
# state, the repo count and the source. `paths` holds the project paths below
# /workspaces, such as groups/acme/renovate, one per line.
print_mounts() {
  local mode="$1" rows="$2" paths="$3" first=true kind name state repos src
  # Sorted on the dir names groups and projects, then shown as the kinds group and project
  rows="$(LC_ALL=C sort -t$'\t' -k1,1 -k2,2 <<<"$rows" | awk -F'\t' -v OFS='\t' 'NF { sub(/s$/, "", $1); print }')"
  [[ -n "$rows" ]] || return 0

  if [[ -z "$mode" ]]; then
    printf 'KIND\tNAME\tSTATE\tREPOS\tSOURCE\n%s\n' "$rows" | column -t -s$'\t'
    return 0
  fi

  while IFS=$'\t' read -r kind name state repos src; do
    [[ "$first" == true ]] || echo
    first=false
    if [[ "$repos" == - ]]; then
      echo "$name ($kind, $state)  $src"
    else
      echo "$name ($kind, $state, repos: $repos)  $src"
    fi
    awk -v d="${kind}s/$name" 'index($0, d "/") == 1 || $0 == d { print "  " substr($0, index($0, "/") + 1) }' <<<"$paths"
  done <<<"$rows"
}

# --- Writing ---

# Replace one whole line in the mount list. Read whole, then written back with `>`, which
# truncates the file in place and so keeps its mode.
replace_line() {
  local old="$1" new="$2" contents
  contents="$(awk -v old="$old" -v new="$new" '$0 == old { print new; next } 1' "$MOUNTS")"
  printf '%s\n' "$contents" >"$MOUNTS"
}
