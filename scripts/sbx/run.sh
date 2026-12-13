#!/usr/bin/env bash
# Start an agent in the sandbox of the sbx recipes, in a folder that the sandbox mounts.
#
# Usage: run.sh <name> <agent> <folder> [argument...]
#
# <folder> is a folder on the Mac, and the agent starts at the path where the sandbox mounts it.
# A folder with two mounts starts below /workspaces, not at its host path. Exits 1 when the
# sandbox does not mount the folder.
#
# Each agent gets the flag that skips its approval prompts, as in the agent recipes of the
# devcontainer: the microVM is the isolation boundary. Another name, such as fish, runs as it
# is. The arguments go to the agent.
#
# COLORTERM and TERM_PROGRAM are the values of the host terminal, for the colors and the
# notifications of the agent.
#
# Run via: just sbx run <agent> [folder] [arguments]
set -euo pipefail

PROG="$(basename "$0" .sh)"
name="${1?usage: $PROG <name> <agent> <folder> [argument...]}"
agent="${2?usage: $PROG <name> <agent> <folder> [argument...]}"
folder="$(cd "${3?usage: $PROG <name> <agent> <folder> [argument...]}" && pwd)"
shift 3

workdir="$(sbx ls --format json | jq -r --arg name "$name" --arg folder "$folder" '
  [.[] | select(.name == $name) | .mounts[] | split(":")
    | select(.[0] as $source | ($folder + "/") | startswith($source + "/"))]
  | (sort_by(.[0] == .[1]) | .[0]) // empty
  | .[1] + $folder[(.[0] | length):]')"
if [[ -z "$workdir" ]]; then
  echo "The sandbox does not mount $folder." >&2
  echo "Add the folder with \`just add-project\`. Then remove the sandbox, and the next run" >&2
  echo "creates it again with the folder: sbx rm $name" >&2
  exit 1
fi

case "$agent" in
  claude) set -- claude --dangerously-skip-permissions "$@" ;;
  codex) set -- codex --dangerously-bypass-approvals-and-sandbox "$@" ;;
  pi) set -- pi --approve "$@" ;;
  omp) set -- omp --auto-approve "$@" ;;
  *) set -- "$agent" "$@" ;;
esac
exec sbx exec -it -e "COLORTERM=${COLORTERM:-}" -e "TERM_PROGRAM=${TERM_PROGRAM:-}" \
  -w "$workdir" "$name" "$@"
