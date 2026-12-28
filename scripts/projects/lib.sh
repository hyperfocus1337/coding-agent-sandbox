#!/usr/bin/env bash
# Shared helpers for the project mount recipes: add-project, project-source and
# rename-project, and for scripts/sbx/setup/host/projects.sh. Sourced, not run.
#
# The sandbox mounts the folders of the mount list, one line each. A group line names an org
# dir under ~/Repositories, with every repo in it. A project line names one dir from outside
# that tree. These functions are the only readers and writers of that line, so its format is
# defined in mount_line below and nowhere else.
#
# The sandbox mounts each folder at its path on the Mac. The recipes and cbx name a mount by its
# key, groups/<org> or projects/<name>, which follows from the path: see mount_key.
#
# Callers set PROG, then source this file next to themselves.

# The file the mounts live in. It is not in git: sbx/mounts.yml.example shows its lines.
MOUNTS="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/sbx/mounts.yml"

# --- The mount line format ---

# One mount line, and the only place the format is written:
#   - <folder>
mount_line() {
  printf -- '- %s\n' "$1"
}

# The folder of a mount line, in the ${HOME} form the mount list stores. An older line has a
# colon and a second path after the folder, which no reader needs.
line_source() {
  sed -E 's/^[[:space:]]*-[[:space:]]*//' <<<"${1%%:*}"
}

# The key of a mount line, such as groups/acme
line_key() {
  mount_key "$(expand_home "$(line_source "$1")")"
}

# --- Paths ---

# A path inside the home dir is stored with a literal ${HOME}, so the mount list stays
# portable to a machine with a different home.
# shellcheck disable=SC2016  # ${HOME} is written literally, expand_home expands it
shorten_home() {
  case "$1" in
    "$HOME"/*) printf '${HOME}%s\n' "${1#"$HOME"}" ;;
    *) printf '%s\n' "$1" ;;
  esac
}

# The inverse. The shell does not expand a ${HOME} that it reads from a file, so it has to go
# before a path out of the mount list names anything on disk.
expand_home() {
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

# The key of the mount of a dir: groups/<org> for an org dir, else projects/<name>
mount_key() {
  if [[ "$(dirname "$1")" == "$HOME/Repositories" ]]; then
    printf 'groups/%s\n' "$(basename "$1")"
  else
    printf 'projects/%s\n' "$(basename "$1")"
  fi
}

# --- Lookups ---

# Every group and project mount line
all_mounts() {
  awk '/^[[:space:]]*-[[:space:]]+([$][{]HOME[}])?\//' "$MOUNTS"
}

# Every mount line with this key
mount_lines() {
  local line
  while IFS= read -r line; do
    [[ -z "$line" || "$(line_key "$line")" != "$1" ]] || printf '%s\n' "$line"
  done <<<"$(all_mounts)"
}

# The one mount line that holds a key or a path below one: groups/acme and
# groups/acme/renovate both find the groups/acme line. Prints it, or fails with a
# message when no mount holds the path, or more than one line mounts it.
find_mount() {
  local path="$1" key lines
  case "$path" in
    groups/?* | projects/?*)
      key="$(cut -d/ -f1-2 <<<"$path")"
      lines="$(mount_lines "$key")"
      ;;
    *) lines="" ;;
  esac
  if [[ -z "$lines" ]]; then
    echo "$PROG: '$path' is not in a group or project mount" >&2
    return 1
  fi
  if [[ "$(grep -c '' <<<"$lines")" -gt 1 ]]; then
    echo "$PROG: '$key' is mounted more than once in $MOUNTS, so fix that first" >&2
    return 1
  fi
  printf '%s\n' "$lines"
}

# --- The table ---

# Print the mounts as a table, or with --group as one heading per mount with its project
# keys below. scripts/sbx/setup/host/projects.sh calls it.
#
# A row is five fields with a tab between: the dir groups or projects, the name, the
# state, the repo count and the source. `paths` holds the project paths that start with the
# key of their mount, such as groups/acme/renovate, one per line.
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
