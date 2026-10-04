#!/usr/bin/env bash
set -euo pipefail

# ── Container and package paths ───────────────────────────────────────────
if [[ "${DEVCONTAINER:-}" != true ]]; then
    echo 'error: run agent updates inside the devcontainer' >&2
    exit 1
fi

# Use the existing CLI bin directory so the updated Pi and Codex commands stay on PATH.
export PNPM_HOME=/usr/local/share/npm-global

# ── Agent updates ─────────────────────────────────────────────────────────
status=0
echo 'Updating Pi...'
pnpm add -g --ignore-scripts @earendil-works/pi-coding-agent@latest || status=1
echo 'Updating OMP...'
omp update || status=1
echo 'Updating Claude...'
claude update || status=1
echo 'Updating Codex...'
pnpm add -g @openai/codex@latest || status=1

# ── Version check ─────────────────────────────────────────────────────────
echo 'Checking agent versions...'
for agent in pi omp claude codex; do
    "$agent" --version || status=1
done

exit "$status"
