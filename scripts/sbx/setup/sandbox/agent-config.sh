#!/usr/bin/env bash
# Apply the agent config to the home of a new sandbox. Runs in the sandbox.
#
# Usage: agent-config.sh <source>
#
# The source is the chezmoi source of the agent config, the coding-agent-config repository, at
# its path on the Mac. A sandbox that does not mount it gets no config.
#
# ~/.config/chezmoi is a shared folder of the kit, so the state of chezmoi stays through a new
# sandbox. The targets on the disk of the sandbox, such as ~/.config/fish, do not. chezmoi then
# finds targets that are gone since it wrote them, and asks before it writes each one again.
#
# So this applies in two steps:
#   1. With --force, which does not ask: only the targets that are gone, and the folders whose
#      mode changed. Neither has content to lose.
#   2. Without --force: all the rest, as `just chezmoi` of the source does. chezmoi then checks
#      each file at the moment that it writes it. It cannot ask here, so it reports a file that
#      changed since it wrote it, leaves the file as it is, and goes on. The status is then 1,
#      and `just chezmoi-sandbox` of the source asks about each such file.
#
# Without a state, chezmoi never wrote the shared folders: they are new, and `just sbx seed`
# fills only an empty folder. So this applies nothing then, and `just sbx install-extensions`
# applies the config after the seed.
#
# --safe=false: see `just chezmoi` of the source.
#
# Run via: just sbx create
set -euo pipefail

source_dir="${1?usage: agent-config.sh <source>}"
[[ -d "$source_dir" && -f "$HOME/.config/chezmoi/chezmoistate.boltdb" ]] || exit 0

paths=(--source "$source_dir" --destination "$HOME")
# Each line: two columns, a space, and a target that an apply changes.
status() {
  chezmoi status "${paths[@]}" --path-style absolute --include "$1"
}

# The first column is D for a target that is gone since chezmoi wrote it, and M for one that
# changed. A folder that is there changed in its mode only.
targets="$(status dirs,files,symlinks)"
folders="$(status dirs)"
lost=()
while IFS= read -r line; do
  [[ "$line" != D* ]] || lost+=("${line:3}")
done <<<"$targets"
while IFS= read -r line; do
  [[ "$line" != M* || ! -d "${line:3}" || -L "${line:3}" ]] || lost+=("${line:3}")
done <<<"$folders"
# Without a target, the apply would write all targets. --recursive=false keeps the apply of a
# folder away from the files in it.
[[ ${#lost[@]} -eq 0 ]] ||
  chezmoi apply --safe=false --force --no-tty --recursive=false "${paths[@]}" "${lost[@]}"

chezmoi apply --safe=false --no-tty --keep-going "${paths[@]}" </dev/null
