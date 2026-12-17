#!/usr/bin/env bash
# List the agent sessions that run in a sandbox, one line each: the folder and the agent.
#
# Usage: agents.sh <sandbox>
#
# run.sh starts each agent with AGENT_NAME in its environment. `sbx exec` starts a program
# without a parent in the sandbox, so a session is a process with that mark and the parent 0.
# The processes of root are not readable, and no agent runs as root. `sbx exec` starts a
# stopped sandbox, so a caller checks the state first.
#
# Run via: just sbx agents
set -euo pipefail

# shellcheck disable=SC2016
sbx exec "${1?usage: agents.sh <sandbox>}" sh -c '
for environ in /proc/[0-9]*/environ; do
    name="$({ tr "\0" "\n" <"$environ" | sed -n "s/^AGENT_NAME=//p"; } 2>/dev/null)"
    [ -n "$name" ] || continue
    dir="${environ%/environ}"
    [ "$(sed -n "s/^PPid:[[:space:]]*//p" "$dir/status")" = 0 ] || continue
    echo "  $(readlink "$dir/cwd"): $name"
done
true'
