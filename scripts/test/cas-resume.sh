#!/bin/bash
#
# Checks the resume commands that cas gives exec.sh for each agent form,
# against stubs of just, docker and fzf, so no agent starts and no container is touched.
# exec.sh keeps AGENT_RESUME in the Herdr tab label, and AGENT_RESUME_ID with the session id
# for {}; its own test is exec.py.
#
#   scripts/test/cas-resume.sh
set -u
FUNCTION=$(cd "$(dirname "$0")/../.." && pwd)/host/fish/functions/cas.fish
WORK=$(mktemp -d "${TMPDIR:-/tmp}/cas-resume-test.XXXXXX") || exit 1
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

mkdir -p "$WORK/bin"
# The agent recipes print the commands they got, and what they would run
cat >"$WORK/bin/just" <<'EOF'
#!/bin/bash
shift 4
case "$1" in
  --evaluate) echo sandbox ;;
  projects) echo acme/renovate ;;
  resolve-project) echo "groups/acme/${2##*/}" ;;
  *) printf '%s|%s|%s\n' "${AGENT_RESUME-unset}" "${AGENT_RESUME_ID-unset}" "$*" ;;
esac
EOF
printf '#!/bin/sh\necho true\n' >"$WORK/bin/docker"
printf '#!/bin/sh\nhead -1\n' >"$WORK/bin/fzf"
chmod +x "$WORK/bin/"*

# --no-config: the fish config puts its own PATH first, which would skip the stubs
run() {
  PATH="$WORK/bin:$PATH" fish --no-config -c "source '$FUNCTION'; cas \$argv" -- "$@" </dev/null
}
[ "$(PATH="$WORK/bin:$PATH" fish --no-config -c 'command -s just')" = "$WORK/bin/just" ] || {
  echo "FAIL the just stub is not first on PATH"
  exit 1
}

ID=0e015fb1-3d05-45bd-b882-51b4b4d120d7
# A new Claude, Codex or Pi session has nothing to resume before its first message
check "claude: new session" "$(run claude renovate)" \
  "unset|cas resume claude {} groups/acme/renovate|claude groups/acme/renovate"
check "claude: fzf pick" "$(run claude)" \
  "unset|cas resume claude {} acme/renovate|claude acme/renovate"
check "claude: newest session" "$(run resume claude renovate)" \
  "cas resume claude groups/acme/renovate|cas resume claude {} groups/acme/renovate|resume groups/acme/renovate"
check "claude: id without a project" "$(run resume claude $ID)" \
  "cas resume claude $ID|cas resume claude {}|claude . --resume $ID"
check "pi: id and project" "$(run resume pi $ID renovate)" \
  "cas resume pi $ID groups/acme/renovate|cas resume pi {} groups/acme/renovate|pi groups/acme/renovate --session $ID"
check "codex: new session" "$(run codex renovate)" \
  "unset|cas resume codex {} groups/acme/renovate|codex groups/acme/renovate"
check "codex: id and project" "$(run resume codex $ID renovate)" \
  "cas resume codex $ID groups/acme/renovate|cas resume codex {} groups/acme/renovate|codex groups/acme/renovate resume $ID"
check "omp: new session comes back as the newest" "$(run omp renovate)" \
  "cas resume omp groups/acme/renovate|unset|omp groups/acme/renovate"
check "omp: id and project" "$(run resume omp $ID renovate)" \
  "cas resume omp $ID groups/acme/renovate|unset|omp groups/acme/renovate --resume $ID"
check "an id with shell text is escaped" "$(run resume claude "$ID';x" renovate | cut -d'|' -f1)" \
  "cas resume claude \"$ID';x\" groups/acme/renovate"
check "the old order names the new one" "$(
  run claude resume renovate 2>&1
  echo "status $?"
)" \
  "cas: resume comes first: cas resume claude renovate
status 2"
check "resume without an agent is refused" "$(
  run resume renovate 2>&1 | head -1
  echo "status ${PIPESTATUS[0]}"
)" \
  "cas: resume takes an agent first: claude, codex, pi or omp
status 2"

exit $FAIL
