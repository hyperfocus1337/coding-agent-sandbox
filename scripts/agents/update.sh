#!/usr/bin/env bash
set -euo pipefail

# ── Container and package paths ───────────────────────────────────────────
if [[ "${DEVCONTAINER:-}" == true ]]; then
	# Use the container's CLI bin directory; preserve the host's pnpm settings.
	export PNPM_HOME=/usr/local/share/npm-global
	echo 'Updating container agents...'
else
	echo 'Updating host agents...'
fi

# ── Agent updates ─────────────────────────────────────────────────────────
status=0
echo 'Updating Pi and its extensions...'
pi update --all || status=1
echo 'Updating OMP...'
omp update || status=1
echo 'Updating Codex...'
if [[ "${DEVCONTAINER:-}" == true ]]; then
	pnpm add -g @openai/codex@latest || status=1
elif codex_bin=$(command -v codex) && pnpm_bin=$(pnpm bin -g) && [[ "$codex_bin" -ef "$pnpm_bin/codex" ]]; then
	pnpm add -g @openai/codex@latest || status=1
else
	echo 'error: host Codex is not the pnpm-managed executable; update it with its installer' >&2
	status=1
fi
echo 'Updating Claude...'
claude update || status=1
echo 'Updating Claude plugins...'
# The CLI has no "update all" command, so refresh the catalogs and then update each user-scope plugin.
claude plugin marketplace update || status=1
if plugins=$(claude plugin list --json | jq -r '.[] | select(.scope == "user") | .id'); then
	for plugin in $plugins; do
		claude plugin update --scope user "$plugin" || status=1
	done
else
	status=1
fi

# ── Version check ─────────────────────────────────────────────────────────
echo 'Checking agent versions...'
for agent in pi omp claude codex; do
	"$agent" --version || status=1
done

exit "$status"
