#!/usr/bin/env bash
# Run an agent in the container, and stop it when the host terminal closes.
#
# Usage: exec.sh <container> <fish-command> [docker-exec-option...]
#
# When a terminal window closes, the docker exec client gets SIGHUP and exits, but
# Docker does not pass the signal to the process it started in the container (moby
# #9098). That process keeps its own pty, which the daemon holds open, so the agent
# runs on with no one attached. This marks every process of the session with a unique
# AGENT_EXEC_ID in its environment, which its children inherit. On SIGHUP or SIGTERM,
# it sends SIGHUP to every process with that mark, and SIGKILL 5 seconds later to the
# ones that are still there.
#
# The client runs in the background, so `wait` returns as soon as a signal comes in.
# Bash gives a background command /dev/null as stdin, so 0<&0 keeps the terminal.
set -u

container="${1?usage: exec.sh <container> <fish-command> [docker-exec-option...]}"
command="${2?usage: exec.sh <container> <fish-command> [docker-exec-option...]}"
shift 2
id="$(uuidgen)"

# Runs in the container. $1 is the id. The sh that runs it does not have the mark.
# shellcheck disable=SC2016
stop_script='
marked() {
    for environ in /proc/[0-9]*/environ; do
        grep -qzx "AGENT_EXEC_ID=$1" "$environ" 2>/dev/null || continue
        pid="${environ#/proc/}"
        echo "${pid%/environ}"
    done
}
kill -HUP $(marked "$1") 2>/dev/null
sleep 5
kill -KILL $(marked "$1") 2>/dev/null
true'

stop() {
    trap '' HUP TERM
    kill "${client-}" 2>/dev/null
    # -d: the cleanup goes on in the container after this host process is gone.
    docker exec -d -u user "$container" sh -c "$stop_script" sh "$id" >/dev/null 2>&1
    exit "$1"
}

trap 'stop 129' HUP
trap 'stop 143' TERM
docker exec -it -u user -e TERM_PROGRAM -e COLORTERM -e "AGENT_EXEC_ID=$id" "$@" "$container" fish -C "$command" 0<&0 &
client=$!
wait "$client"
