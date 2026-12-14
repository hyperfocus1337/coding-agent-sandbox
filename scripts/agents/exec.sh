#!/usr/bin/env bash
# Run an agent in the container, and stop it when the host terminal closes. In Herdr, keep on
# the terminal the command that gets back into the session, which the reopen-tab mod runs when
# you reopen a closed tab.
#
# Usage: exec.sh <container> <fish-command> [docker-exec-option...]
#        AGENT_RUNTIME=sbx exec.sh <sandbox> <folder> <program> [argument...]
#
# With AGENT_RUNTIME=sbx, the session is in a sandbox of Docker Sandboxes: sbx exec takes the
# place of docker exec, and the program starts in the folder, without fish around it. sbx exec
# leaves the program running after a hangup, as docker exec does. See
# docs/guides/docker-sandboxes.md.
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
# A closed tab hangs up the terminal too, so the agent stops with it. reopen-tab reruns the
# resume command of the tab when you open it again, so the caller names that command:
#
#   AGENT_RESUME     the command kept from the start, such as
#                    `cas resume claude projects/chezmoi` for a resumed session. Unset
#                    for a new session, which has nothing to resume yet.
#   AGENT_RESUME_ID  the command for one saved session, with {} for its id, such as
#                    `cas resume claude {} projects/chezmoi`
#
# Both are host shell commands. In Herdr (HC_TERMINAL_ID), the command goes in the terminal
# label coding-agent-sandbox.resume. With neither set, or outside Herdr, nothing is kept. See
# docs/guides/agent-resume.md.
#
# While the agent works, a caffeinate on the Mac holds off idle sleep, which would pause the
# Docker VM and the agent with it. See docs/guides/agent-sleep.md.
set -u

container="${1?usage: exec.sh <container> <fish-command> [docker-exec-option...]}"
command="${2?usage: exec.sh <container> <fish-command> [docker-exec-option...]}"
shift 2
# A Linux host can be without uuidgen. An empty mark would be the mark of each session.
id="$(uuidgen 2>/dev/null || cat /proc/sys/kernel/random/uuid)"

# --- Runtime ---

# The command that runs a probe, and the command of the session in the terminal. For a sandbox,
# <fish-command> holds the folder, and the other arguments are the program and its arguments.
sbx=
[[ "${AGENT_RUNTIME:-}" == sbx ]] && sbx=1
if [[ -n "$sbx" ]]; then
  short=(sbx exec "$container")
  launch=(sbx exec -it -e "COLORTERM=${COLORTERM:-}" -e "TERM_PROGRAM=${TERM_PROGRAM:-}"
    -e "AGENT_EXEC_ID=$id" -w "$command" "$container" "$@")
else
  short=(docker exec -u agent "$@" "$container")
  launch=(docker exec -it -u agent -e TERM_PROGRAM -e COLORTERM -e "AGENT_EXEC_ID=$id" "$@"
    "$container" fish -C "$command")
fi

# True while the container, or the sandbox, runs.
running() {
  if [[ -n "$sbx" ]]; then
    sbx ls --format json 2>/dev/null |
      jq -e --arg name "$container" 'any(.[]; .name == $name and .status == "running")' >/dev/null
  else
    [[ "$(docker inspect -f '{{.State.Running}}' "$container" 2>/dev/null)" == true ]]
  fi
}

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
rm -f /tmp/agent-state/"$1".state /tmp/agent-state/"$1".session
true'

# --- Session state: sleep prevention, and resume after a reopened Herdr tab ---

# Runs in the container, with the exec options of the session. $1 is the mark. Prints
# two lines: "working" while the agent works, else "idle"; then the id of the saved session
# that the agent is in now, else nothing. A session with no message has nothing to resume, so
# after a /clear or a /new the binding keeps the old session until the next message.
#
# Claude keeps ~/.claude/sessions/<pid>.json for each running process, with its status, and
# moves it to the new id on /clear. Pi (the agent-state extension) and Codex (its hooks) write
# /tmp/agent-state/<mark>.state and .session, as coding-agent-config sets them up.
#
# shortcut: the Claude file is internal to Claude Code, and Oh My Pi and Freehand write no
# state, so they never hold the Mac awake and their binding stays AGENT_RESUME. Move Claude to
# hooks if the file changes, and add a writer when Oh My Pi gets an extension API.
# shellcheck disable=SC2016
probe_script='
state= id=
for environ in $(grep -lsxzF "AGENT_EXEC_ID=$1" /proc/[0-9]*/environ); do
    pid="${environ#/proc/}"
    file=~/.claude/sessions/"${pid%/environ}".json
    grep -qsF "\"kind\":\"interactive\"" "$file" || continue
    grep -qsF "\"status\":\"busy\"" "$file" && state=working
    id=$(sed -n "s/.*\"sessionId\":\"\([0-9a-f-]*\)\".*/\1/p" "$file")
    grep -qsF "\"role\":\"user\"" ~/.claude/projects/*/"$id".jsonl || id=
    break
done
[ "$(cat /tmp/agent-state/"$1".state 2>/dev/null)" = working ] && state=working
if [ -z "$id" ] && id=$(cat /tmp/agent-state/"$1".session 2>/dev/null) && [ -n "$id" ]; then
    saved=
    for file in ~/.pi/agent/sessions/*/*_"$id".jsonl ~/.codex/sessions/*/*/*/rollout-*-"$id".jsonl; do
        [ -e "$file" ] && saved=1
    done
    [ -n "$saved" ] || id=
fi
echo "${state:-idle}"
echo "$id"
true'

# The Herdr terminal that keeps the command
in_herdr=
[[ -n "${HC_TERMINAL_ID:-}" ]] && command -v hc >/dev/null && in_herdr=1
resume=
[[ -n "$in_herdr" && -n "${AGENT_RESUME:-}${AGENT_RESUME_ID:-}" ]] && resume=1
# The label that the reopen-tab mod of Herdr reads
label=coding-agent-sandbox.resume
# Only macOS has caffeinate
awake=
command -v caffeinate >/dev/null && awake=1

keep() {
  hc label "$HC_TERMINAL_ID" "$label=$1" >/dev/null 2>&1
}

drop() {
  hc label "$HC_TERMINAL_ID" "$label=" >/dev/null 2>&1
}

# Holds off idle sleep while $1 is "working", and lets it go otherwise. -w ends caffeinate
# with this script, also when a SIGKILL skips the cleanup.
hold=
hold_awake() {
  if [[ "$1" == working && -n "$awake" ]]; then
    [[ -n "$hold" ]] && kill -0 "$hold" 2>/dev/null && return
    caffeinate -i -w $$ &
    hold=$!
  elif [[ -n "$hold" ]]; then
    kill "$hold" 2>/dev/null
    wait "$hold" 2>/dev/null
    hold=
  fi
}

# Every 5 seconds, asks the container what the agent does: holds the Mac awake while it works,
# and keeps the binding up to date, because the session id changes on /clear, and when the
# agent switches to another session.
#
# The id comes from the container, and Herdr runs the binding on the host. So only a
# strict UUID gets into the command: anything else would let the container choose what
# the host runs.
watch() {
  # Exit at the next safe point, so no binding is written after forget() cleared it
  trap 'hold_awake idle; exit 0' TERM
  local kept="${AGENT_RESUME:-}" probe state found now
  # A new session drops the command that an earlier session of this terminal kept
  if [[ -n "$resume" ]]; then
    if [[ -n "$kept" ]]; then keep "$kept"; else drop; fi
  fi
  [[ -n "$awake" || (-n "$resume" && -n "${AGENT_RESUME_ID:-}") ]] || return 0
  while true; do
    # No output, so the sleep that stays after a kill of this function holds no pipe of the caller
    sleep 5 >/dev/null 2>&1 &
    wait $!
    probe="$("${short[@]}" sh -c "$probe_script" sh "$id" 2>/dev/null)"
    {
      read -r state
      read -r found
    } <<<"$probe"
    hold_awake "$state"
    [[ -n "$resume" && -n "${AGENT_RESUME_ID:-}" ]] || continue
    [[ "$found" =~ ^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$ ]] || continue
    now="${AGENT_RESUME_ID//"{}"/$found}"
    if [[ "$now" != "$kept" ]] && keep "$now"; then
      kept="$now"
    fi
  done
}

# After the agent ended with status $1, remove its binding, unless the session was lost
# rather than ended. A hangup is a closed Herdr tab, and goes through stop()
# instead. A container that is not running is a stop, a restart, or a Mac shutdown that stopped
# the Docker VM before the terminal app quit. The session must come back after all three.
forget() {
  [[ -n "${watcher-}" ]] || return 0
  kill "$watcher" 2>/dev/null
  wait "$watcher" 2>/dev/null
  [[ -n "$resume" ]] || return 0
  (($1 < 128)) || return 0
  running || return 0
  drop
}

# --- Session ---

# The binding stays: a hangup is the one case it is kept for. Run by the traps below.
# shellcheck disable=SC2329
stop() {
  trap '' HUP TERM
  kill "${client-}" "${watcher-}" 2>/dev/null
  if [[ -n "$sbx" ]]; then
    # sbx exec has no -d. In the background, with the hangup ignored as the trap above sets it,
    # the cleanup goes on after this host process is gone.
    sbx exec "$container" sh -c "$stop_script" sh "$id" </dev/null >/dev/null 2>&1 &
  else
    # -d: the cleanup goes on in the container after this host process is gone.
    docker exec -d -u agent "$container" sh -c "$stop_script" sh "$id" >/dev/null 2>&1
  fi
  exit "$1"
}

trap 'stop 129' HUP
trap 'stop 143' TERM
watch &
watcher=$!
"${launch[@]}" 0<&0 &
client=$!
wait "$client"
status=$?
forget "$status"
exit "$status"
