#!/usr/bin/env bash
set -euo pipefail

# ── Container and package paths ───────────────────────────────────────────
if [[ "${DEVCONTAINER:-}" == true ]]; then
	# Use the container's CLI bin directory; preserve the host's pnpm settings.
	export PNPM_HOME=/usr/local/share/npm-global
	platform=devcontainer
else
	platform=host
fi

# Carry the host terminal's color choice through non-interactive docker exec.
color=${UPDATE_AGENTS_COLOR:-auto}
if [[ "$color" == auto ]]; then
	color=0
	if [[ -t 1 && "${TERM:-}" != dumb && -z "${NO_COLOR:-}" ]]; then
		color=1
	fi
fi
reset= progress= success= failure= platform_color=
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

# ── Agent updates ─────────────────────────────────────────────────────────
status=0
report RUN 'Agent updates'
run_step 'Pi / CLI + extensions' pi update --all
run_step 'OMP / CLI' omp update
if [[ "${DEVCONTAINER:-}" == true ]]; then
	run_step 'Codex / CLI (pnpm)' pnpm add -g @openai/codex@latest
elif codex_bin=$(command -v codex) && pnpm_bin=$(pnpm bin -g) && [[ "$codex_bin" -ef "$pnpm_bin/codex" ]]; then
	run_step 'Codex / CLI (pnpm)' pnpm add -g @openai/codex@latest
else
	echo 'error: host Codex is not the pnpm-managed executable; update it with its installer' >&2
	report FAIL 'Codex / CLI: not managed by pnpm'
	status=1
fi
run_step 'Claude / CLI' claude update
# The CLI has no "update all" command, so refresh the catalogs and then update each user-scope plugin.
run_step 'Claude / plugin marketplaces' claude plugin marketplace update
report RUN 'Claude / user plugin discovery'
if plugins=$(claude plugin list --json | jq -r '.[] | select(.scope == "user") | .id'); then
	report OK 'Claude / user plugin discovery'
	for plugin in $plugins; do
		run_step "Claude / plugin $plugin" claude plugin update --scope user "$plugin"
	done
else
	report FAIL 'Claude / user plugin discovery'
	status=1
fi

# ── Version check ─────────────────────────────────────────────────────────
for agent in pi omp claude codex; do
	run_step "$agent / version check" "$agent" --version
done

if [[ "$status" == 0 ]]; then
	report OK 'All updates and version checks completed'
else
	report FAIL 'Updates finished with errors; see FAIL entries above'
fi

exit "$status"
