#!/usr/bin/env bash
# Start an agent in the sandbox of the sbx recipes, in a folder that the sandbox mounts.
#
# Usage: run.sh <name> <agent> <folder> [argument...]
#
# <folder> is a folder on the Mac, and the agent starts there: the sandbox mounts each folder at
# its host path. Exits 1 when the sandbox does not mount the folder.
#
# Each agent gets the flag that skips its approval prompts, as in the agent recipes of the
# devcontainer: the microVM is the isolation boundary. Freehand has no approval prompts, so it
# gets no flag. Another name, such as fish, runs as it is. The arguments go to the agent.
#
# scripts/agents/exec.sh starts the session, as it does for the devcontainer: it gives the agent
# the COLORTERM and TERM_PROGRAM of the host terminal, for its colors and notifications, stops
# the agent when the terminal closes, and keeps the Mac awake while the agent works.
#
# Run via: just sbx run <agent> [folder] [arguments]
set -euo pipefail

PROG="$(basename "$0" .sh)"
name="${1?usage: $PROG <name> <agent> <folder> [argument...]}"
agent="${2?usage: $PROG <name> <agent> <folder> [argument...]}"
folder="$(cd "${3?usage: $PROG <name> <agent> <folder> [argument...]}" && pwd)"
shift 3
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# A mount of the kit has another path in the sandbox than on the Mac, so it does not count.
if ! sbx ls --format json | jq -e --arg name "$name" --arg folder "$folder" '
  any(.[] | select(.name == $name) | .mounts[] | split(":") | select(.[0] == .[-1]) | .[0];
    . as $source | ($folder + "/") | startswith($source + "/"))' >/dev/null; then
  echo "The sandbox does not mount $folder." >&2
  echo "Add the folder with \`just add-project\`. Then remove the sandbox, and the next run" >&2
  echo "creates it again with the folder: sbx rm $name" >&2
  exit 1
fi

case "$agent" in
  claude) set -- claude --dangerously-skip-permissions "$@" ;;
  codex) set -- codex --dangerously-bypass-approvals-and-sandbox "$@" ;;
  pi)
    # Pi sends a notification only with its notify extension. The fish expression of the Justfile
    # finds the file in the sandbox. After `--`, fish passes the arguments on as they are.
    notify="$(just --justfile "$here/../../../Justfile" --evaluate PI_NOTIFY_EXTENSION)"
    set -- fish -c "exec pi --approve --extension $notify \$argv" -- "$@"
    ;;
  omp) set -- omp --auto-approve "$@" ;;
  freehand) set -- freehand "$@" ;;
  *)
    set -- "$agent" "$@"
    agent=
    ;;
esac
# `just sbx agents` finds the sessions of the agents by this mark, and reads the agent from it.
[[ -z "$agent" ]] || set -- env "AGENT_NAME=$agent" "$@"
AGENT_RUNTIME=sbx exec bash "$here/../../agents/exec.sh" "$name" "$folder" "$@"
