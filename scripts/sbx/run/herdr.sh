#!/usr/bin/env bash
# Run a command in a sandbox that runs, for the machine of Herdr. A stopped sandbox stays stopped.
#
# Usage: herdr.sh <name> <command>...
#
# herdr-core reaches a machine with its --via command, and runs that command again each time the
# line ends. `sbx exec` starts a stopped sandbox. So with `sbx exec` as the --via command, a
# sandbox starts again 2 seconds after each stop: `just sbx stop` frees no memory, and a restore
# runs below a sandbox that writes to its folders.
#
# This runs the command only in a sandbox that runs. For any other state it exits with 1, and
# Herdr shows the machine as not connected until an agent or `just sbx start` starts the sandbox.
#
# Add the machine with: just sbx herdr-add
set -euo pipefail

name="${1?usage: herdr.sh <name> <command>...}"
shift

if ! sbx ls --format json |
  jq -e --arg name "$name" 'any(.[]; .name == $name and .status == "running")' >/dev/null; then
  echo "herdr: the sandbox $name does not run" >&2
  exit 1
fi
exec sbx exec -i "$name" "$@"
