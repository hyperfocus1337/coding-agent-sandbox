#!/usr/bin/env bash
# The group and project mounts as a table, with the state of each mount and the number
# of repos the container sees in it.
#
# Usage: table.sh <container> [--group]
#
# --group prints each mount as a heading, with the project keys in it indented below,
# instead of one row per mount.
#
# list.sh reads the container, which is what the agents see. This reads the override,
# which is what the next `just up` applies, and compares the two. The states:
#   mounted   in the override and in the container
#   pending   in the override, not in the container yet: `just up` mounts it
#   missing   the host directory is gone, so compose would mount an empty dir
#   unlisted  in the container, not in the override: a removed mount
# With the container down, every mount whose directory exists shows as pending, and
# REPOS shows `-`.
#
# Run from the repository root via: just projects-table, or just projects-grouped
set -euo pipefail

PROG="$(basename "$0" .sh)"
# shellcheck source-path=SCRIPTDIR
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

container="${1?usage: $PROG <container> [--group]}"
case "${2-}" in
  '' | --group) mode="${2-}" ;;
  *)
    echo "$PROG: unknown flag '$2', expected --group" >&2
    exit 2
    ;;
esac

# Shown in place of ${HOME}. Quoted, since a bare ~ in a substitution expands to $HOME
tilde="~"

# Both empty when the container is down. find prints the mounts that exist, and fails
# on a missing groups or projects dir, which is not an error here.
in_container="$(docker exec -u agent -w /workspaces "$container" \
  find groups projects -mindepth 1 -maxdepth 1 2>/dev/null || true)"
paths="$(bash "$(dirname "${BASH_SOURCE[0]}")/list.sh" "$container" --paths 2>/dev/null || true)"

rows="$(
  all_mounts | while IFS= read -r line; do
    src="$(line_source "$line")"
    dest="$(line_dest "$line")"
    repos=-
    if [[ ! -d "$(from_compose_path "$src")" ]]; then
      state=missing
    elif grep -qxF "$dest" <<<"$in_container"; then
      state=mounted
      repos="$(awk -v d="$dest" '$0 == d || index($0, d "/") == 1 { n++ } END { print n + 0 }' <<<"$paths")"
    else
      state=pending
    fi
    printf '%s\t%s\t%s\t%s\t%s\n' "${dest%%/*}" "${dest#*/}" "$state" "$repos" "${src/#\$\{HOME\}/$tilde}"
  done
)"

# Mounts in the container that no override line has
while IFS= read -r dest; do
  [[ -z "$dest" ]] && continue
  [[ -n "$(mount_lines "$dest")" ]] || rows+=$'\n'"${dest%%/*}"$'\t'"${dest#*/}"$'\t'unlisted$'\t'-$'\t'-
done <<<"$in_container"

# Sorted on the dir names groups and projects, then shown as the kinds group and project
rows="$(LC_ALL=C sort -t$'\t' -k1,1 -k2,2 <<<"$rows" | awk -F'\t' -v OFS='\t' 'NF { sub(/s$/, "", $1); print }')"
[[ -n "$rows" ]] || exit 0

if [[ -z "$mode" ]]; then
  printf 'KIND\tNAME\tSTATE\tREPOS\tSOURCE\n%s\n' "$rows" | column -t -s$'\t'
  exit 0
fi

first=true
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
