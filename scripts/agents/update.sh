#!/usr/bin/env bash
set -euo pipefail

# --- Platform and package paths ---
if [[ "${DEVCONTAINER:-}" == true ]]; then
  # Use the container's CLI bin directory; preserve the host's pnpm settings.
  export PNPM_HOME=/usr/local/share/npm-global
  platform=devcontainer
  # The image sets DEVCONTAINER in a sandbox of Docker Sandboxes too. sbx sets this variable.
  [[ -z "${SANDBOX_VM_ID:-}" ]] || platform=sandbox
else
  platform=host
fi

# --- Output colors ---
# Carry the host terminal's color choice through non-interactive docker exec.
color=${UPDATE_AGENTS_COLOR:-auto}
if [[ "$color" == auto ]]; then
  color=0
  if [[ -t 1 && "${TERM:-}" != dumb && -z "${NO_COLOR:-}" ]]; then
    color=1
  fi
fi
reset='' progress='' success='' failure='' platform_color=''
if [[ "$color" == 1 ]]; then
  reset=$'\033[0m'
  progress=$'\033[33m'
  success=$'\033[32m'
  failure=$'\033[31m'
  if [[ "$platform" == host ]]; then
    platform_color=$'\033[36m'
  else
    platform_color=$'\033[35m'
  fi
fi

# --- Progress reporting helpers ---
report() {
  local state=$1 label=$2 state_color=$progress
  case "$state" in
    OK) state_color=$success ;;
    FAIL) state_color=$failure ;;
  esac
  printf '%s[%s]%s %s%-4s%s %s\n' \
    "$platform_color" "$platform" "$reset" "$state_color" "$state" "$reset" "$label"
}

run_step() {
  local label=$1
  shift
  report RUN "$label"
  if "$@"; then
    report OK "$label"
  else
    report FAIL "$label"
    status=1
  fi
}

# --- Agent updates ---
status=0
report RUN 'Agent updates'
run_step 'Pi / CLI + extensions' pi update --all
run_step 'OMP / CLI' omp update
if [[ "${DEVCONTAINER:-}" == true ]]; then
  run_step 'Codex / CLI (pnpm)' pnpm add -g @openai/codex@latest
elif codex_bin=$(type -ap codex | head -n 1) && pnpm_bin=$(pnpm bin -g) && [[ "$codex_bin" -ef "$pnpm_bin/codex" ]]; then
  run_step 'Codex / CLI (pnpm)' pnpm add -g @openai/codex@latest
else
  echo 'error: host Codex is not the pnpm-managed executable; update it with its installer' >&2
  report FAIL 'Codex / CLI: not managed by pnpm'
  status=1
fi
run_step 'Claude / CLI' claude update

# --- Version checks ---
for agent in pi omp claude codex; do
  run_step "$agent / version check" "$agent" --version
done

# --- Final result ---
if [[ "$status" == 0 ]]; then
  report OK 'All updates and version checks completed'
else
  report FAIL 'Updates finished with errors; see FAIL entries above'
fi

exit "$status"
