#!/usr/bin/env bash
# Watch a sandbox of Docker Sandboxes: the views of `just sbx top`.
#
# Usage: top.sh <sandbox> [--sessions | --htop | --ps | --stats]
#
# The views are those of the monitor recipes of the devcontainer, with the same script. That
# script runs as root, for the reason given at `agent-usage` in the Justfile. Its rows
# "container" and "vm" are the processes of the sandbox and its microVM. sbx has no command like
# `docker stats`, so --stats is vmstat in the sandbox: the totals of the microVM, one line each
# 2 seconds, memory in MiB.
#
# sbx exec leaves the program of a view running in the sandbox after a hangup, as it does for an
# agent (see ../agents/exec.sh). So each live view gets a mark in its environment, and a closed
# terminal stops the processes with that mark. Ctrl-C reaches the program, and needs no cleanup.
#
# Run via: just sbx top
set -euo pipefail

name="${1?usage: top.sh <sandbox> [--sessions | --htop | --ps | --stats]}"
view="${2:-}"
monitor="$(cat "$(dirname "${BASH_SOURCE[0]}")/agent-usage.py")"
# A Linux host can be without uuidgen, see ../../agents/exec.sh.
id="$(uuidgen 2>/dev/null || cat /proc/sys/kernel/random/uuid)"

# Runs in the sandbox as root, which can read the environment of each process. $1 is the mark.
# The sh that runs it does not have the mark.
# shellcheck disable=SC2016
stop_script='
for environ in /proc/[0-9]*/environ; do
    grep -qzx "TOP_VIEW_ID=$1" "$environ" 2>/dev/null || continue
    pid="${environ#/proc/}"
    kill "${pid%/environ}" 2>/dev/null
done
true'

# Run by the traps of live().
# shellcheck disable=SC2329
stop() {
  trap '' HUP TERM
  kill "$client" 2>/dev/null || true
  # sbx exec has no -d. In the background, with the hangup ignored as the trap above sets it,
  # the cleanup goes on after this host process is gone.
  sbx exec -u root "$name" sh -c "$stop_script" sh "$id" </dev/null >/dev/null 2>&1 &
  exit "$1"
}

# Runs a view as the user $1 until it ends, or until the terminal closes.
live() {
  local user="$1"
  shift
  trap 'stop 129' HUP
  trap 'stop 143' TERM
  # The client runs in the background, so `wait` returns as soon as a signal comes in. Bash
  # gives a background command /dev/null as stdin, so 0<&0 keeps the terminal.
  sbx exec -it -u "$user" -e "TOP_VIEW_ID=$id" "$name" "$@" 0<&0 &
  client=$!
  wait "$client"
}

case "$view" in
  "") live root watch -t -n 1 -x python3 -c "$monitor" ;;
  --sessions) live root watch -t -n 2 -x python3 -c "$monitor" --sessions ;;
  --htop) live agent htop ;;
  --ps) exec sbx exec "$name" ps -eo pid,user,%cpu,%mem,rss,etime,args --forest ww ;;
  --stats) live agent vmstat -w -S M 2 ;;
  *)
    echo "top: unknown view: $view" >&2
    exit 2
    ;;
esac
