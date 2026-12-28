#!/bin/bash
#
# Checks the recipes that cbx runs for each agent form and the resume commands that it gives
# exec.sh, against stubs of just, fzf and pbcopy, so no agent starts and no sandbox is touched.
# exec.sh keeps AGENT_RESUME in the Herdr tab label, and AGENT_RESUME_ID with the session id
# for {}; its own test is exec.py.
#
# It also checks the commands that change something: add, rename, and the copy of the resume
# commands after a stop.
#
#   scripts/test/cbx-resume.sh
set -u
FUNCTION=$(cd "$(dirname "$0")/../.." && pwd)/host/fish/functions/cbx.fish
WORK=$(mktemp -d "${TMPDIR:-/tmp}/cbx-resume-test.XXXXXX") || exit 1
WORK=$(cd "$WORK" && pwd -P) || exit 1
trap 'rm -rf "$WORK"' EXIT

FAIL=0
check() {
  if [ "$2" = "$3" ]; then
    echo "ok   $1"
  else
    FAIL=1
    printf 'FAIL %s\n  got:    %s\n  wanted: %s\n' "$1" "$2" "$3"
  fi
}

mkdir -p "$WORK/bin" "$WORK/here"
# The run recipe prints the commands it got, and what it would run. A project resolves to a
# folder below /repos/acme. The mount recipes of the Justfile come without the module name sbx,
# and write what they got to a log. STUB_STATE is the state of the one mount of the table, and
# STUB_DIR is the folder that each project resolves to.
cat >"$WORK/bin/just" <<'EOF'
#!/bin/bash
shift 2
[ "$1" != sbx ] || shift
case "$1" in
  projects)
    if [ "${2-}" = --table ]; then
      echo "group  acme  ${STUB_STATE:-mounted}  1  ~/Repositories/acme"
    else
      echo acme/renovate
    fi
    ;;
  resolve-project) echo "${STUB_DIR:-/repos/acme/${2##*/}}" ;;
  mount-path) echo "groups/acme/${2##*/}" ;;
  status) echo running ;;
  sessions) echo "acme/renovate (Example title): $2 0e015fb1 /repos/acme/renovate" ;;
  agents) ;;
  scratch) echo "  4.0K  /tmp/agent-scratch, newest first:" ;;
  add-project)
    if [ "$2" = --dry-run ]; then
      echo "would mount: /repos/${!#} as groups/${!#}"
    else
      echo "$*" >>"$LOG"
    fi
    ;;
  rename-project)
    echo "$*" >>"$LOG"
    exit 4
    ;;
  *) printf '%s|%s|%s\n' "${AGENT_RESUME-unset}" "${AGENT_RESUME_ID-unset}" "$*" ;;
esac
EOF
printf '#!/bin/sh\nhead -1\n' >"$WORK/bin/fzf"
# LOG is for the stub to expand
# shellcheck disable=SC2016
printf '#!/bin/sh\ncat >"$LOG.clipboard"\n' >"$WORK/bin/pbcopy"
chmod +x "$WORK/bin/"*
export LOG="$WORK/log"
echo y >"$WORK/yes"

# --no-config: the fish config puts its own PATH first, which would skip the stubs
# ANSWER names a file with the answer to a question of cbx. Without it, a question gets no.
run() {
  (cd "$WORK/here" && PATH="$WORK/bin:$PATH" fish --no-config -c "source '$FUNCTION'; cbx \$argv" -- "$@" <"${ANSWER:-/dev/null}")
}
[ "$(PATH="$WORK/bin:$PATH" fish --no-config -c 'command -s just')" = "$WORK/bin/just" ] || {
  echo "FAIL the just stub is not first on PATH"
  exit 1
}

ID=0e015fb1-3d05-45bd-b882-51b4b4d120d7
P=/repos/acme/renovate
# A new Claude, Codex or Pi session has nothing to resume before its first message
check "claude: new session" "$(run claude renovate)" \
  "unset|cbx resume claude {} $P|run claude $P"
check "claude: fzf pick" "$(run claude)" \
  "unset|cbx resume claude {} $P|run claude $P"
check "claude: newest session" "$(run resume claude renovate)" \
  "cbx resume claude $P|cbx resume claude {} $P|run claude $P --continue"
check "claude: id in the current folder" "$(run resume claude $ID)" \
  "cbx resume claude $ID /repos/acme/here|cbx resume claude {} /repos/acme/here|run claude /repos/acme/here --resume $ID"
check "pi: id and project" "$(run resume pi $ID renovate)" \
  "cbx resume pi $ID $P|cbx resume pi {} $P|run pi $P --session $ID"
check "codex: newest session" "$(run resume codex renovate)" \
  "cbx resume codex $P|cbx resume codex {} $P|run codex $P resume --last"
check "codex: id and project" "$(run resume codex $ID renovate)" \
  "cbx resume codex $ID $P|cbx resume codex {} $P|run codex $P resume $ID"
check "omp: new session comes back as the newest" "$(run omp renovate)" \
  "cbx resume omp $P|unset|run omp $P"
check "omp: id and project" "$(run resume omp $ID renovate)" \
  "cbx resume omp $ID $P|unset|run omp $P --resume $ID"
FID=20261214-070000-0a1b2c
check "freehand: new session comes back as the newest" "$(run freehand renovate)" \
  "cbx resume freehand $P|unset|run freehand $P"
check "freehand: newest session" "$(run resume freehand renovate)" \
  "cbx resume freehand $P|unset|run freehand $P --continue"
check "freehand: its own id form and project" "$(run resume freehand $FID renovate)" \
  "cbx resume freehand $FID $P|unset|run freehand $P --resume $FID"
check "shell: a shell keeps no resume command" "$(run shell renovate)" \
  "unset|unset|run fish $P"
check "an id with shell text is escaped" "$(run resume claude "$ID';x" renovate | cut -d'|' -f1)" \
  "cbx resume claude \"$ID';x\" $P"
check "codex: an id needs its project" "$(
  run resume codex $ID 2>&1
  echo "status $?"
)" \
  "cbx: name the project of the session: cbx resume codex $ID <project>
status 2"
check "the old order names the new one" "$(
  run claude resume renovate 2>&1
  echo "status $?"
)" \
  "cbx: resume comes first: cbx resume claude renovate
status 2"
check "resume without an agent is refused" "$(
  run resume renovate 2>&1 | head -1
  echo "status ${PIPESTATUS[0]}"
)" \
  "cbx: resume takes an agent first: claude, codex, pi, omp or freehand
status 2"
check "the help of a command is its own text" "$(run claude --help | head -1)" \
  "usage: cbx claude [<project>]"
check "a view goes to the recipe" "$(run top --stats)" \
  "unset|unset|top --stats"
check "an unknown view is refused" "$(
  run projects --tabel 2>&1 | head -1
  echo "status ${PIPESTATUS[0]}"
)" \
  "cbx: projects takes at most one of --table --group, not: --tabel
status 2"

# The backticks quote a command for the reader
# shellcheck disable=SC2016
check "add writes the mount and names the command that applies it" "$(
  STUB_STATE=pending run add acme --no-recreate 2>&1
  cat "$LOG"
)" \
  'cbx: added the mount /repos/acme
cbx: not applied. Run `cbx --recreate` to apply it.
add-project acme'
rm -f "$LOG"
check "add without a pending mount has nothing to apply" "$(run add group acme 2>&1 && cat "$LOG")" \
  "cbx: added the mount /repos/acme
add-project --group acme"
rm -f "$LOG"
check "rename asks, then gives the recipe the key of the mount and the path below it" "$(
  ANSWER="$WORK/yes" run rename renovate example 2>&1 && cat "$LOG"
)" \
  "cbx: rename $P to /repos/acme/example
rename-project groups/acme/renovate example"
rm -f "$LOG"
check "rename without a yes changes nothing" "$(
  run rename renovate example >/dev/null 2>&1
  echo "status $?"
  cat "$LOG" 2>/dev/null
)" \
  "status 1"
check "rename refuses a folder that holds the repository of cbx" "$(
  STUB_DIR="$HOME/Repositories/agents" ANSWER="$WORK/yes" run rename agents example 2>&1 | head -1
  cat "$LOG" 2>/dev/null
)" \
  "cbx: refused. This rename moves $HOME/Repositories/agents/coding-agent-sandbox."
check "a confirmed stop copies the resume commands" "$(
  ANSWER="$WORK/yes" run --stop 2>/dev/null
  cat "$LOG.clipboard"
)" \
  "unset|unset|stop
cbx resume claude 0e015fb1 $P # acme/renovate (Example title)"
rm -f "$LOG.clipboard"
check "a refused stop stops nothing and copies nothing" "$(
  run --stop 2>/dev/null
  echo "status $?"
  cat "$LOG.clipboard" 2>/dev/null
)" \
  "status 1"
rm -f "$LOG.clipboard"
check "recreate gets the template before it asks and removes the sandbox" "$(
  ANSWER="$WORK/yes" run --recreate 2>/dev/null
)" \
  "unset|unset|pull-template
unset|unset|rm
unset|unset|start"
rm -f "$LOG.clipboard"
check "recreate shows the scratch files before it asks" "$(
  run --recreate 2>&1 | grep -A 1 "scratch files"
)" \
  "cbx: the scratch files of the agents go too. Copy what you want to keep first:
  4.0K  /tmp/agent-scratch, newest first:"
rm -f "$LOG.clipboard"

exit $FAIL
