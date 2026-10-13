#!/usr/bin/env bash
# The project mounts as a table, sorted by the group each one is mounted from, with the
# state of each mount.
#
# Usage: table.sh <container> [--group]
#
# --group prints each group as a heading with its project count, and the projects of
# that group indented below it, instead of a GROUP column.
#
# list.sh reads the container, which is what the agents see. This reads the override,
# which is what the next `just up` applies, and compares the two. The group is the
# directory under ~/Repositories (the org), or the parent dir for a mount from outside it.
# The states:
#   mounted   in the override and under /workspaces
#   pending   in the override, not under /workspaces yet: `just up` mounts it
#   missing   the host directory is gone, so compose would mount an empty dir
#   unlisted  under /workspaces, not in the override: a removed mount or a plain dir
# With the container down, every mount whose directory exists shows as pending.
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

# Empty when the container is down
in_container="$(docker exec -u user "$container" ls /workspaces 2>/dev/null || true)"

rows="$(
    awk -F: '$2 ~ "^/workspaces/"' "$OVERRIDE" | while IFS= read -r line; do
        src="$(line_source "$line")"
        name="$(cut -d: -f2 <<<"$line")"
        name="${name#/workspaces/}"
        # shellcheck disable=SC2016  # matches the literal ${HOME} the override stores
        case "$src" in
        '${HOME}/Repositories/'*/*)
            group="${src#'${HOME}/Repositories/'}"
            group="${group%/*}"
            ;;
        *) group="$(dirname "$src")" ;;
        esac
        if [[ ! -d "$(from_compose_path "$src")" ]]; then
            state=missing
        elif grep -qxF "$name" <<<"$in_container"; then
            state=mounted
        else
            state=pending
        fi
        printf '%s\t%s\t%s\t%s\n' "${group/#\$\{HOME\}/$tilde}" "$name" "$state" "${src/#\$\{HOME\}/$tilde}"
    done
)"

# Dirs under /workspaces that no override line mounts
while IFS= read -r name; do
    [[ -z "$name" ]] && continue
    cut -f2 <<<"$rows" | grep -qxF "$name" || rows+=$'\n'"(not in override)"$'\t'"$name"$'\t'"unlisted"$'\t'"-"
done <<<"$in_container"

rows="$(LC_ALL=C sort -t$'\t' -k1,1 -k2,2 <<<"$rows")"

if [[ -z "$mode" ]]; then
    printf 'GROUP\tPROJECT\tSTATE\tSOURCE\n%s\n' "$rows" | column -t -s$'\t'
    exit 0
fi

# Two passes: the first finds the column widths and the count per group, so every
# group lines up with the others. The format is built with sprintf, since the BSD awk
# on macOS has no `*` width.
awk -F'\t' '
{ row[NR] = $0; count[$1]++
  if (length($2) > w2) w2 = length($2)
  if (length($3) > w3) w3 = length($3) }
END {
  fmt = sprintf("  %%-%ds  %%-%ds  %%s\n", w2, w3)
  for (n = 1; n <= NR; n++) {
    split(row[n], f, "\t")
    if (f[1] != prev) {
      if (n > 1) print ""
      printf "%s (%d)\n", f[1], count[f[1]]
      prev = f[1]
    }
    printf fmt, f[2], f[3], f[4]
  }
}' <<<"$rows"
