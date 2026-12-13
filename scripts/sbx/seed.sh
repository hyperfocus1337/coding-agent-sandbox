#!/usr/bin/env bash
# Fill the shared folders of the agent-state kit from the devcontainer and from config/.
#
# Usage: seed.sh <name> <container>
#
# The shared folders of the kit start empty. This fills them from what the devcontainer has, so
# the sandbox needs no new logins:
#   - Each folder of the kit that is empty gets the files of the same path in the devcontainer:
#     logins, settings, skills and history. A folder with files stays as it is, so a second run
#     does not put old files over the work of the sandbox. Not ~/.ssh: the devcontainer has
#     private keys there, and the sandbox uses the SSH agent of the Mac. Not the folders of
#     herdr-core: a host Herdr refuses two machines with the identity of one core.
#   - The devcontainer has a project below /workspaces, and the sandbox has it at its path on
#     the Mac. So paths.py changes the paths of the group and project mounts in each copy.
#   - git reads ~/.config/git/config and ~/.gitconfig, and sbx writes the second file. So
#     config/.gitconfig, with the git identity, goes next to the first file, which includes it.
#   - ~/.ssh gets config/.ssh/config and the public keys of SBX_SSH_KEYS (.env).
#   - ~/.config/herdr-core gets config/herdr-core/config.toml, the settings of herdr-core.
#   - direnv approves each .envrc below the folders of the sandbox, as it does below /workspaces
#     in the devcontainer.
#   - sbx sets GH_TOKEN in the sandbox to a placeholder, and its proxy puts in the token of the
#     sbx secret store. So the GitHub token of the devcontainer goes into that store.
#   - A path in the sandbox is the path on the Mac, so a session does not show where it runs.
#     The status lines of Claude Code (ccstatusline) and Pi (pi-footer) get `sbx` on yellow at
#     the start of their first line. The sandbox has its own copy of both configs.
# The files of config/, the token, the marks and the direnv config are written again at each run.
#
# config/ is the one of the main checkout, also when this script runs from a git worktree: its
# files are not in git.
#
# Run via: just sbx seed
set -euo pipefail

PROG="$(basename "$0" .sh)"
name="${1?usage: $PROG <name> <container>}"
container="${2?usage: $PROG <name> <container>}"

git_dir="$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --path-format=absolute --git-common-dir)"
root="$(dirname "$git_dir")"
# shellcheck source-path=SCRIPTDIR/../projects
. "$root/scripts/projects/lib.sh"
mounts="$(sbx inspect "$name" --format json | jq '.mounts')"

# The folder on the Mac of a path below /home/agent
dir() {
  jq -er --arg path "/home/agent/$1" '.[$path]' <<<"$mounts" && return
  echo "The sandbox has no mount at ~/$1. Remove it, and the next run creates it again" >&2
  echo "with the current kit: sbx rm $name" >&2
  return 1
}
git="$(dir .config/git)"
ssh="$(dir .ssh)"

# --- Agent state and GitHub token, from the devcontainer ---

if docker container inspect "$container" >/dev/null 2>&1; then
  copied=()
  while IFS=$'\t' read -r path target; do
    if [[ "$path" == */.ssh || "$path" == */herdr-core ]]; then
      continue
    elif [[ -n "$(ls -A "$target")" ]]; then
      echo "Kept $path: the folder has files."
    elif docker cp -q "$container:$path/." "$target"; then
      echo "Copied $path from the devcontainer."
      copied+=("$path=$target")
    else
      echo "Skipped $path: the copy failed." >&2
    fi
  done < <(jq -r 'to_entries[] | "\(.key)\t\(.value)"' <<<"$mounts")
  if [[ ${#copied[@]} -gt 0 && -f "$OVERRIDE" ]]; then
    maps=()
    while IFS= read -r line; do
      maps+=(--map "/workspaces/$(line_dest "$line")=$(from_compose_path "$(line_source "$line")")")
    done < <(all_mounts)
    python3 "$root/scripts/sbx/paths.py" ${maps[@]+"${maps[@]}"} "${copied[@]}"
  fi
  if token="$(docker exec -u agent "$container" gh auth token 2>/dev/null)"; then
    sbx secret set github --force <<<"$token"
    echo "Stored the GitHub token of the devcontainer in the sbx secret store."
  else
    echo "No GitHub token: gh has no login in the devcontainer, or it does not run." >&2
  fi
else
  echo "No devcontainer, so no agent state and no GitHub token." >&2
fi

# --- Mark of the sandbox in the status lines ---

# Put widgets in front of the first line of a status line config, when they are not there.
mark() { # <config file> <widgets, a JSON array; the first one has the id sbx>
  [[ -f "$1" ]] || return 0
  if jq --argjson widgets "$2" \
    'if any(.lines[0][]; .id == "sbx") then . else .lines[0] |= $widgets + . end' "$1" >"$1.mark"; then
    mv "$1.mark" "$1"
    echo "Marked the status line in $1."
  else
    rm -f "$1.mark"
    echo "No mark in $1: jq cannot change it." >&2
  fi
}
# The powerline theme of ccstatusline sets the colors of each widget, but not of the output of a
# command. `merge` keeps the mark in the segment of the next widget, so the theme colors and the
# columns of the other widgets stay as they are.
mark "$(jq -r '.["/home/agent/.config/ccstatusline"] // empty' <<<"$mounts")/settings.json" '[
  {"id": "sbx", "type": "custom-command", "commandPath": "printf \"\\033[1;30;43m sbx \\033[0m\"",
    "preserveColors": true, "merge": true}]'
# The separator takes the background of the widget after it, the folder widget of the footer.
mark "$(jq -r '.["/home/agent/.pi"] // empty' <<<"$mounts")/agent/extensions/pi-footer.json" '[
  {"id": "sbx", "type": "custom-text",
    "options": {"raw": true, "text": "sbx", "fg": "black", "bg": "yellow", "bold": true}},
  {"id": "sbx-separator", "type": "separator",
    "options": {"separator": "powerline-right-spaced", "fg": "yellow", "bg": "ansi256:240"}}]'

# --- direnv ---

# The folders are the ones of create.sh: this repository, and the sources of the group and
# project mounts of the compose override.
if direnv="$(jq -er '.["/home/agent/.config/direnv"]' <<<"$mounts")"; then
  prefixes=("$root")
  while IFS= read -r line; do
    prefixes+=("$(from_compose_path "$(line_source "$line")")")
  done < <([[ ! -f "$OVERRIDE" ]] || all_mounts)
  printf '# Written by the seed of the sandbox. direnv approves each .envrc below these folders.\n[whitelist]\nprefix = %s\n' \
    "$(jq -cn '$ARGS.positional' --args "${prefixes[@]}")" >"$direnv/direnv.toml"
  echo "Wrote the direnv config."
fi

# --- Git identity, SSH files and herdr-core settings, from config/ ---

if [[ -f "$root/config/.gitconfig" ]]; then
  cp "$root/config/.gitconfig" "$git/gitconfig"
  git config --file "$git/config" --replace-all include.path gitconfig '^gitconfig$'
  echo "Copied config/.gitconfig."
fi

if herdr="$(jq -er '.["/home/agent/.config/herdr-core"]' <<<"$mounts")"; then
  cp "$root/config/herdr-core/config.toml" "$herdr/"
  echo "Copied config/herdr-core/config.toml."
fi

if [[ -f "$root/config/.ssh/config" ]]; then
  cp "$root/config/.ssh/config" "$ssh/"
  echo "Copied config/.ssh/config."
fi
for key in ${SBX_SSH_KEYS:-}; do
  case "$key" in /*) ;; *) key="$HOME/.ssh/$key" ;; esac
  if [[ -f "$key.pub" ]]; then
    cp "$key.pub" "$ssh/"
    echo "Copied $key.pub."
  else
    echo "No $key.pub. Make it with: ssh-keygen -y -f $key > $key.pub" >&2
  fi
done
