#!/usr/bin/env bash
# Resolve a project name to the path it names under /workspaces, and stop it there when
# no mounted project matches.
#
# Usage: resolve.sh <container> <target> [<cli>]
#
# The agent recipes do `cd <path>` inside the container. A name that is not mounted
# fails that cd, and the agent then runs in /workspaces, on the whole tree instead of
# the project. Checking first turns that into one message.
#
# <cli> names the front end that message points at: `just` (the default) or `cas`. The
# two have different names for the same two commands, so this is the one place that
# knows both.
#
# A project key is the path below groups/ or projects/, such as acme/renovate. The
# target matches a key when, after some leading segments are dropped, it starts with the
# end of that key. So `renovate`, `acme/renovate/src` and ~/Repositories/acme/renovate
# all match acme/renovate, and anything after the key is kept: `renovate/src` resolves
# to groups/acme/renovate/src. The fewest dropped segments win, then the longest
# matched end: gitlab/components/python matches the key of that name, not the key
# gitlab/gitlab with components/python as subdir. Two keys that are still level are an
# error that lists both, so the user can type more of the path. When no key matches, a
# target that is the start of a group key, such as `acme` or ~/Repositories/acme,
# resolves to that dir: groups/acme.
#
# When neither matches, a dir that exists in a group mount, such as a new repo with no .git
# yet, resolves to its path: ~/Repositories/acme/new is groups/acme/new.
#
# Prints the resolved path, relative to /workspaces. Exits 1 when no key matches, when
# the match is ambiguous, or when the listing could not be read.
#
# Run from the repository root via: just resolve-project <target>
set -euo pipefail

usage="usage: resolve.sh <container> <target> [<cli>]"
container="${1?$usage}"
target="${2?$usage}"
# The backticks quote a command for the reader, so the hints stay single-quoted
# shellcheck disable=SC2016
if [[ "${3-just}" == cas ]]; then
  prog=cas
  hint='Run `cas projects` to see the projects, or `cas add <path>` to mount it.'
else
  prog=resolve-project
  hint='Run `just projects` to see the projects, or `just add-project <path>` to mount it.'
fi

# `.` is /workspaces itself, which is the container WORKDIR. `just resume-session` lands
# there on purpose: resuming by id ignores the cwd.
if [[ "$target" == "." ]]; then
  echo .
  exit
fi

paths="$(bash "$(dirname "${BASH_SOURCE[0]}")/list.sh" "$container" --paths)"
# Leading and trailing slashes carry no segment
rest="${target#/}"
rest="${rest%/}"
while [[ -n "$rest" ]]; do
  keys=()
  resolved=()
  longest=0
  while IFS= read -r path; do
    [[ -n "$path" ]] || continue
    key="${path#*/}"
    # Try the key, then each shorter end of it. The quotes make the end a literal string,
    # so a name with a glob character still matches only itself.
    end="$key"
    while true; do
      if [[ "$rest" == "$end" || "$rest" == "$end"/* ]]; then
        if ((${#end} > longest)); then
          keys=()
          resolved=()
          longest=${#end}
        fi
        if ((${#end} == longest)); then
          keys+=("$key")
          resolved+=("${path%"$end"}$rest")
        fi
        break
      fi
      [[ "$end" == */* ]] || break
      end="${end#*/}"
    done
  done <<<"$paths"
  if ((${#keys[@]} == 1)); then
    printf '%s\n' "${resolved[0]}"
    exit
  elif ((${#keys[@]} > 1)); then
    echo "$prog: '$target' matches more than one project:" >&2
    printf '  %s\n' "${keys[@]}" >&2
    echo "Type more of the path, for example '${keys[0]}'." >&2
    exit 1
  fi
  # A dir that holds repos, such as the group acme or ~/Repositories/acme, is the path
  # itself, so an agent can work across those repos. Only the start of a group key
  # matches, and a repo of the same name, matched above, wins.
  while IFS= read -r path; do
    if [[ "$path" == "groups/$rest"/* ]]; then
      printf 'groups/%s\n' "$rest"
      exit
    fi
  done <<<"$paths"
  [[ "$rest" == */* ]] || break
  rest="${rest#*/}"
done

# No key and no group dir matched. The listing only holds git repos, so a dir in a group
# that is not one yet is looked up in the container, fewest dropped segments first. A
# target with a . or .. segment is skipped, so it cannot climb out of the mount.
candidates=""
rest="${target#/}"
rest="${rest%/}"
if [[ "/$rest/" != */./* && "/$rest/" != */../* ]]; then
  while [[ -n "$rest" ]]; do
    candidates+="groups/$rest"$'\n'
    [[ "$rest" == */* ]] || break
    rest="${rest#*/}"
  done
fi
if [[ -n "$candidates" ]]; then
  found="$(
    docker exec -i -u agent "$container" bash -s <<EOF
cd /workspaces || exit 1
while IFS= read -r p; do
    [[ -n "\$p" && -d "\$p" ]] && { echo "\$p"; break; }
done <<'LIST'
$candidates
LIST
EOF
  )" || true
  if [[ -n "$found" ]]; then
    printf '%s\n' "$found"
    exit
  fi
fi

echo "$prog: '$target' is not mounted in the container" >&2
echo "$hint" >&2
exit 1
