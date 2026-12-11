#!/usr/bin/env bash
# Ask before a lifecycle recipe kills the agent sessions that run in the container.
#
# Usage: confirm-kill.sh <container> [--list | compose-file-option...]
#
# With compose file options, the kill is the recreate `docker compose up` does when the
# config changed, so it asks only then. Compose labels the container with the hash of
# the config it was built from, and `config --hash` gives the current one. A newer image
# also makes compose recreate, and is not caught here.
#
# Every agent recipe starts its agent through scripts/agents/exec.sh, which marks the
# processes of the session with AGENT_EXEC_ID. The fish at the root of each session runs
# `cd <project>; <agent> ...`, which names both. A `just cd` shell has no mark, so it is
# not listed.
#
# --list prints the sessions and exits 0 without asking. cas uses it to name the agents
# next to its own Claude list, under its own question.
#
# Exits 0 without asking when SANDBOX_CONFIRMED is set (the caller asked already, as cas
# does), when the container is not running, or when no agent session runs in it. Exits
# non-zero when the user declines, or when stdin is not a terminal to ask on.
#
# Run from the repository root via: just stop, rm, restart, recreate, up
set -euo pipefail

container="${1?usage: confirm-kill.sh <container> [--list | compose-file-option...]}"
shift
list=false
if [[ "${1:-}" == --list ]]; then
  list=true
  shift
fi

[[ -z "${SANDBOX_CONFIRMED:-}" ]] || exit 0
[[ "$(docker inspect -f '{{.State.Running}}' "$container" 2>/dev/null || true)" == true ]] || exit 0

if (($#)); then
  built="$(docker inspect -f '{{index .Config.Labels "com.docker.compose.config-hash"}}' "$container")"
  wanted="$(docker compose "$@" config --hash sandbox | cut -d' ' -f2)"
  [[ "$built" != "$wanted" ]] || exit 0
fi

# Runs as agent: root in the container cannot read the environ of the processes of agent.
# shellcheck disable=SC2016
sessions="$(docker exec -u agent "$container" sh -c '
for environ in /proc/[0-9]*/environ; do
    grep -qz "^AGENT_EXEC_ID=" "$environ" 2>/dev/null || continue
    dir="${environ%/environ}"
    [ "$(cat "$dir/comm")" = fish ] && tr "\0" " " <"$dir/cmdline" && echo
done
true' | sed -n 's/^fish -C cd \([^;]*\); \([^ ]*\).*/  \1: \2/p')"
if $list; then
  [[ -z "$sessions" ]] || printf '%s\n' "$sessions"
  exit 0
fi
[[ -n "$sessions" ]] || exit 0

printf 'Agent sessions running in %s:\n%s\n' "$container" "$sessions" >&2
read -r -p "Kill them? [y/N] " answer
[[ "$answer" == [yY] ]]
