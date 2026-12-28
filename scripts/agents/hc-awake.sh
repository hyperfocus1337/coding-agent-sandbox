#!/usr/bin/env bash
# Hold off idle sleep of the Mac while an agent works that herdr-core (hc) started on a machine,
# such as the sandbox.
#
# Usage: hc-awake.sh [machine]
#
# machine is the name from `hc machine ls`, by default sbx, the name that
# `just sbx herdr-add` gives the sandbox.
#
# exec.sh keeps the Mac awake for the agent session that it starts. An agent that hc starts in
# the sandbox does not go through exec.sh: a tab on the machine in the Herdr window, or a
# helper of another agent. When the Mac sleeps, the sandbox pauses and that agent stops with it.
#
# Every 5 seconds, this asks the host core for its terminals. While a terminal of the machine
# reports the status "working", a caffeinate holds off idle sleep. A terminal that is blocked,
# done or idle does no work, so the Mac can sleep. When hc fails, gives no answer in 20 seconds,
# or the machine is unreachable, no terminal counts as working.
#
# It runs until a signal stops it. The launchd agent local.hyperfocus.hc-awake of the chezmoi
# repository keeps it running. See docs/guides/agent-sleep.md.
set -u

machine="${1:-sbx}"

for program in hc jq caffeinate pgrep perl; do
  command -v "$program" >/dev/null || {
    echo "hc-awake: $program not found" >&2
    exit 1
  }
done

# Holds off idle sleep while $1 is "working", and lets it go otherwise. -w ends caffeinate
# with this script, also when a SIGKILL skips the cleanup.
hold=
hold_awake() {
  if [[ "$1" == working ]]; then
    [[ -n "$hold" ]] && kill -0 "$hold" 2>/dev/null && return
    caffeinate -i -w $$ &
    hold=$!
  elif [[ -n "$hold" ]]; then
    kill "$hold" 2>/dev/null
    wait "$hold" 2>/dev/null
    hold=
  fi
}

# Prints "working" when a terminal of the machine works, else "idle".
#
# Each hc command starts a stopped core, which opens its kept terminals again. So a Mac with no
# core process is idle, and hc is not run. perl gives hc a limit of 20 seconds, as macOS has no
# timeout command: a poll that hangs would keep the last answer, and the hold with it.
# shortcut: a core of another hc session, such as a test, also counts as a core process; read
# the pid of the default session if that starts a stopped core.
state() {
  pgrep -x herdr-core >/dev/null || {
    echo idle
    return
  }
  if perl -e 'alarm 20; exec @ARGV' hc ls --json 2>/dev/null |
    jq -e --arg prefix "$machine/" \
      'any(.terminals[]?; ((.address // "") | tostring | startswith($prefix)) and .status == "working")' \
      >/dev/null 2>&1; then
    echo working
  else
    echo idle
  fi
}

pause=
trap 'hold_awake idle; [[ -n "$pause" ]] && kill "$pause" 2>/dev/null; exit 0' TERM INT HUP
while true; do
  hold_awake "$(state)"
  sleep 5 &
  pause=$!
  wait "$pause"
done
