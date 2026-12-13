#!/bin/bash
#
# Checks the recipes that cbx runs for each agent form and the resume commands that it gives
# exec.sh, against stubs of just and fzf, so no agent starts and no sandbox is touched.
# exec.sh keeps AGENT_RESUME in the Herdr tab label, and AGENT_RESUME_ID with the session id
# for {}; its own test is exec.py. The test of cas is cas-resume.sh.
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
# folder below /repos/acme.
cat >"$WORK/bin/just" <<'EOF'
#!/bin/bash
shift 3
case "$1" in
  projects) echo acme/renovate ;;
  resolve-project) echo "/repos/acme/${2##*/}" ;;
  *) printf '%s|%s|%s\n' "${AGENT_RESUME-unset}" "${AGENT_RESUME_ID-unset}" "$*" ;;
esac
EOF
printf '#!/bin/sh\nhead -1\n' >"$WORK/bin/fzf"
chmod +x "$WORK/bin/"*

# --no-config: the fish config puts its own PATH first, which would skip the stubs
run() {
  (cd "$WORK/here" && PATH="$WORK/bin:$PATH" fish --no-config -c "source '$FUNCTION'; cbx \$argv" -- "$@" </dev/null)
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
  run resume renovate 2>&1
  echo "status $?"
)" \
  "cbx: resume takes an agent first: claude, codex, pi or omp
status 2"
# The backticks quote a command for the reader
# shellcheck disable=SC2016
check "add names the commands that change the mounts" "$(
  run add acme 2>&1 | tail -1
  echo "status ${PIPESTATUS[0]}"
)" \
  'Run `cas add --no-restart ...`, then `cbx --recreate`.
status 2'

exit $FAIL
