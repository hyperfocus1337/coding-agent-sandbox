#!/usr/bin/env bash
# The mounted projects: the git repos in the group mounts, and the project mounts, in
# the container.
#
# Usage: list.sh <container> [--paths]
#
# A group mount (/workspaces/groups/<org>) holds many repos, at any depth. The walk goes
# down one level at a time and stops at a dir that has `.git` (a dir, or a file in a
# worktree or submodule), so it never enters a repo: about 15 ms for 130 repos, where
# `find -name .git -prune` takes seconds. It skips node_modules and .venv, and stops at
# 4 levels below the group dir. A project mount (/workspaces/projects/<name>) is one
# project as it is, git repo or not.
#
# Prints one key per line, sorted: the path below groups/ or projects/, such as
# acme/renovate or chezmoi. With --paths it prints the path below /workspaces instead,
# such as groups/acme/renovate, which resolve.sh needs to build the cd path.
#
# The container is the source, not the compose override: a mount that was added since
# the container was created is in the override and not in /workspaces, and it is the
# container the agents run in. The walk goes in on stdin, so it needs no file there.
#
# Run from the repository root via: just projects
set -euo pipefail

container="${1?usage: list.sh <container> [--paths]}"
paths="$(
  docker exec -i -u agent "$container" bash -s <<'EOF'
cd /workspaces || exit
walk() {
    local d
    for d in "$1"/*/; do
        d="${d%/}"
        [[ -d "$d" ]] || continue
        case "${d##*/}" in node_modules | .venv) continue ;; esac
        if [[ -e "$d/.git" ]]; then
            echo "$d"
        elif (($2 < 4)); then
            walk "$d" $(($2 + 1))
        fi
    done
}
walk groups 1
for d in projects/*/; do
    [[ -d "$d" ]] && echo "${d%/}"
done
true
EOF
)"
[[ -n "$paths" ]] || exit 0
if [[ "${2-}" == --paths ]]; then
  printf '%s\n' "$paths" | sort
else
  printf '%s\n' "$paths" | sed 's|^[^/]*/||' | sort
fi
