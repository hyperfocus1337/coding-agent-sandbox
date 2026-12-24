#!/usr/bin/env bash
# List the scratch files of the agents in a sandbox, which `sbx rm` deletes with its disk: the size
# of each scratch folder and its 5 newest entries with their date, size and path.
#
# Usage: scratch.sh <sandbox>
#
# Claude Code gives each session a folder below /tmp/claude-<uid>, and the other agents share
# /tmp/agent-scratch. Prints nothing when both are empty. `sbx exec` starts a stopped sandbox, so a
# caller checks the state first.
#
# Run via: just sbx scratch
set -euo pipefail

# shellcheck disable=SC2016
sbx exec "${1?usage: scratch.sh <sandbox>}" sh -c '
# The entries come from stdin, one path for each line.
list() {
    entries="$(while IFS= read -r entry; do
        file="$(find "$entry" -type f -printf "%TY-%Tm-%Td %TT\n" 2>/dev/null | sort | tail -n 1)"
        [ -z "$file" ] || echo "$file $entry"
    done | sort -r | head -n 5)"
    [ -n "$entries" ] || return 0
    echo "  $(du -sh "$1" 2>/dev/null | cut -f 1)  $1, newest first:"
    echo "$entries" | while read -r day _ entry; do
        echo "    $day  $(du -sh "$entry" 2>/dev/null | cut -f 1)  $entry"
    done
}
find /tmp/agent-scratch -mindepth 1 -maxdepth 1 2>/dev/null | list /tmp/agent-scratch
for dir in /tmp/claude-[0-9]*; do
    find "$dir" -type d -name scratchpad -prune 2>/dev/null | list "$dir"
done
true'
