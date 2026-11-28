#!/usr/bin/env bash
# Run an agent in the container, and stop it when the host terminal closes. In cmux and in
# Herdr, keep on the terminal the command that gets back into the session: cmux runs it after
# a cmux quit, and the reopen-tab mod of Herdr when you reopen a closed tab.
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
#
# A cmux quit hangs up the terminal too, so the agent stops with it. cmux reruns the
# resume command of a surface when it opens again, so the caller names that command:
#
#   AGENT_RESUME     the command kept from the start, such as
#                    `cas resume claude projects/chezmoi` for a resumed session. Unset
#                    for a new session, which has nothing to resume yet.
#   AGENT_RESUME_ID  the command for one saved session, with {} for its id, such as
#                    `cas resume claude {} projects/chezmoi`
#
# Both are host shell commands, which cmux runs with `$SHELL -lc`. In Herdr (HC_TERMINAL_ID),
# the command goes in the terminal label coding-agent-sandbox.resume. With neither set, or
# outside cmux and Herdr, nothing is kept. See docs/cmux/resume.md.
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

# --- Resume after a cmux quit or a reopened Herdr tab ---

# Runs in the container, with the docker exec options of the session, so a Pi session
# has its CMUX_PI_STATE_FILE here too. $1 is the mark. Prints the id of the session that
# the agent is in now, once its transcript holds a user message, else nothing. Claude
# writes a transcript at start, but a session with no message has nothing to resume. So
# after a /clear, the binding keeps the old session until the next message.
#
# Claude keeps ~/.claude/sessions/<pid>.json for each running process, and moves it to
# the new id on /clear. Pi has no such file, but the cmux-naming extension, which
# scripts/cmux/pi-cmux.py loads, publishes the id next to the state file.
#
# shortcut: Codex and Oh My Pi name their session nowhere a probe can read, so their
# binding stays AGENT_RESUME. Add a branch here when one of them gets a session index.
# shellcheck disable=SC2016
session_script='
if [ -n "${CMUX_PI_STATE_FILE:-}" ]; then
    id=$(sed -n "s/.*\"session_id\":\"\([0-9a-f-]*\)\".*/\1/p" "${CMUX_PI_STATE_FILE%/*}/naming-result" 2>/dev/null)
    set -- ~/.pi/agent/sessions/*/*_"$id".jsonl
else
    id=
    for environ in $(grep -lsxzF "AGENT_EXEC_ID=$1" /proc/[0-9]*/environ); do
        pid="${environ#/proc/}"
        file=~/.claude/sessions/"${pid%/environ}".json
        grep -qsF "\"kind\":\"interactive\"" "$file" || continue
        id=$(sed -n "s/.*\"sessionId\":\"\([0-9a-f-]*\)\".*/\1/p" "$file")
        break
    done
    set -- ~/.claude/projects/*/"$id".jsonl
fi
[ -n "$id" ] && grep -qsF "\"role\":\"user\"" "$1" && echo "$id"
true'

# The agent, for the name that the Resume Commands menu of cmux shows
agent="${command#*; }"
agent="${agent%% *}"

# The hosts that keep the command: the cmux surface, the Herdr terminal, or both
in_cmux=
in_herdr=
[[ -n "${CMUX_SURFACE_ID:-}" ]] && command -v cmux >/dev/null && in_cmux=1
[[ -n "${HC_TERMINAL_ID:-}" ]] && command -v hc >/dev/null && in_herdr=1
# The label that the reopen-tab mod of Herdr reads
label=coding-agent-sandbox.resume

keep() {
  local failed=0
  if [[ -n "$in_cmux" ]]; then
    cmux surface resume set --kind agent --source coding-agent-sandbox --name "$agent (sandbox)" \
      --cwd=" " --shell "$1" >/dev/null 2>&1 || failed=1
  fi
  if [[ -n "$in_herdr" ]]; then
    hc label "$HC_TERMINAL_ID" "$label=$1" >/dev/null 2>&1 || failed=1
  fi
  return "$failed"
}

drop() {
  [[ -z "$in_cmux" ]] || cmux surface resume clear --source coding-agent-sandbox >/dev/null 2>&1
  [[ -z "$in_herdr" ]] || hc label "$HC_TERMINAL_ID" "$label=" >/dev/null 2>&1
}

# Keeps the binding up to date while the agent runs: the session id changes on /clear,
# and when the agent switches to another session. "$@" is the docker exec options.
#
# The id comes from the container, and cmux or Herdr runs the binding on the host. So only a
# strict UUID gets into the command: anything else would let the container choose what
# the host runs.
track() {
  # Exit at the next safe point, so no binding is written after forget() cleared it
  trap 'exit 0' TERM
  # A new session drops the command that an earlier session of this terminal kept
  local kept="${AGENT_RESUME:-}" found now
  if [[ -n "$kept" ]]; then keep "$kept"; else drop; fi
  [[ -n "${AGENT_RESUME_ID:-}" ]] || return 0
  while true; do
    sleep 5 &
    wait $!
    found="$(docker exec -u user "$@" "$container" sh -c "$session_script" sh "$id" 2>/dev/null)"
    [[ "$found" =~ ^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$ ]] || continue
    now="${AGENT_RESUME_ID//"{}"/$found}"
    if [[ "$now" != "$kept" ]] && keep "$now"; then
      kept="$now"
    fi
  done
}

# After the agent ended with status $1, remove its binding, unless the session was lost
# rather than ended. A hangup is a cmux quit or a closed Herdr tab, and goes through stop()
# instead. A container that is not running is a stop, a restart, or a Mac shutdown that stopped
# the Docker VM before the terminal app quit. The session must come back after all three.
forget() {
  [[ -n "${tracker-}" ]] || return 0
  kill "$tracker" 2>/dev/null
  wait "$tracker" 2>/dev/null
  (($1 < 128)) || return 0
  [[ "$(docker inspect -f '{{.State.Running}}' "$container" 2>/dev/null)" == true ]] || return 0
  drop
}

# --- Session ---

# The binding stays: a hangup is the one case it is kept for. Run by the traps below.
# shellcheck disable=SC2329
stop() {
  trap '' HUP TERM
  kill "${client-}" "${tracker-}" 2>/dev/null
  # -d: the cleanup goes on in the container after this host process is gone.
  docker exec -d -u user "$container" sh -c "$stop_script" sh "$id" >/dev/null 2>&1
  exit "$1"
}

trap 'stop 129' HUP
trap 'stop 143' TERM
if [[ -n "$in_cmux$in_herdr" && -n "${AGENT_RESUME:-}${AGENT_RESUME_ID:-}" ]]; then
  track "$@" &
  tracker=$!
fi
docker exec -it -u user -e TERM_PROGRAM -e COLORTERM -e "AGENT_EXEC_ID=$id" "$@" "$container" fish -C "$command" 0<&0 &
client=$!
wait "$client"
status=$?
forget "$status"
exit "$status"
