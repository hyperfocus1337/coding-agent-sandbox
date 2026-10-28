#!/usr/bin/env bash
# One-off: move the agent state of the old /workspaces/<name> mounts to the group and
# project paths, so that old sessions resume in the new layout.
#
# Usage: migrate-layout.sh <container> <old-override> [--dry-run]
#
# The map comes from the repo lines of the old override: a source
# ${HOME}/Repositories/<org>/<name> goes to groups/<org>/<name>, another source to
# projects/<basename>. A path of a name that is not in the map (a stale session) is
# left alone. Run it with no agent running in the container, because the agents
# rewrite these files.
#
# In the container, as user:
#   - Claude: the dirs in ~/.claude/projects, the projects keys and githubRepoPaths in
#     .claude.json, and the cwd fields of the session files and history.jsonl.
#   - Codex: threads.cwd and project_roots.path in state_5.sqlite, the cwd fields of the
#     rollout files, and the [projects."..."] tables in config.toml.
#   - Pi: the dirs in ~/.pi/agent/sessions, the cwd fields of the session files, and
#     the keys of trust.json.
#
# Only the fields named above change. A path in a tool call or its output stays, as
# the history of what the agent did.
#
# Delete this script with the cutover plan.
set -euo pipefail

container="${1?usage: migrate-layout.sh <container> <old-override> [--dry-run]}"
override="${2?usage: migrate-layout.sh <container> <old-override> [--dry-run]}"
dry="${3-}"

map="$(awk -v home='${HOME}/Repositories/' '
  match($0, /^ *- [^:]+:\/workspaces\/[^\/:]+(:[a-z]+)?$/) {
    line = $0
    sub(/^ *- /, "", line)
    split(line, f, ":")
    name = substr(f[2], 13)
    if (index(f[1], home) == 1 && split(substr(f[1], length(home) + 1), p, "/") == 2) {
      print name "\tgroups/" p[1] "/" p[2]
    } else {
      n = split(f[1], p, "/")
      print name "\tprojects/" p[n]
    }
  }' "$override")"
[[ -n "$map" ]] || {
  echo "no /workspaces/<name> lines in $override" >&2
  exit 1
}

docker exec -i -u user -e MAP="$map" -e DRY="$([[ "$dry" == --dry-run ]] && echo 1)" \
  "$container" bash -s <<'EOF'
set -euo pipefail
declare -A new=()
while IFS=$'\t' read -r old dest; do new[$old]=$dest; done <<<"$MAP"
# Longest name first: the dir name of a subdir session of coding-agent-config also
# starts with the dir name of a shorter project.
mapfile -t olds < <(printf '%s\n' "${!new[@]}" | awk '{ print length, $0 }' | sort -rn | cut -d' ' -f2-)

run() { if [[ -n "$DRY" ]]; then echo "  would run: $*"; else "$@"; fi; }
claude_enc() { sed 's/[^a-zA-Z0-9]/-/g' <<<"$1"; }
pi_enc() { tr / - <<<"$1"; }

# move_dirs <parent> <encoder> <prefix> <suffix>: rename <prefix><enc old>[-rest]<suffix>
move_dirs() {
  local parent=$1 enc=$2 pre=$3 suf=$4 d base core old e target
  for d in "$parent/$pre"*"$suf"; do
    [[ -d "$d" ]] || continue
    base="${d##*/}"
    core="${base%"$suf"}"
    for old in "${olds[@]}"; do
      e="$pre$($enc "$old")"
      [[ "$core" == "$e" || "$core" == "$e"-* ]] || continue
      target="$pre$($enc "${new[$old]}")${core#"$e"}$suf"
      if [[ -e "$parent/$target" ]]; then
        echo "  skipped, $target exists: $base" >&2
      else
        echo "  $base -> $target"
        run mv "$d" "$parent/$target"
      fi
      break
    done
  done
}

# Rewrite "cwd" and "project" fields that hold a mapped path, in the files that have one
sed_args=()
for old in "${olds[@]}"; do
  sed_args+=(-e "s#\"\\(cwd\\|project\\)\":\"/workspaces/$old\\([/\"]\\)#\"\\1\":\"/workspaces/${new[$old]}\\2#g")
done
rewrite_fields() {
  local files
  mapfile -t files < <(rg -l --no-ignore --hidden -g '*.jsonl' '"(cwd|project)":"/workspaces/[^"/]' "$@" 2>/dev/null || true)
  echo "  files with a cwd or project field to check: ${#files[@]}"
  ((${#files[@]})) || return 0
  if [[ -n "$DRY" ]]; then
    sed "${sed_args[@]}" "${files[@]}" | cmp -s - <(cat "${files[@]}") && echo "  no field changes" ||
      echo "  lines that change: $(diff <(cat "${files[@]}") <(sed "${sed_args[@]}" "${files[@]}") | grep -c '^>' || true)"
  else
    sed -i "${sed_args[@]}" "${files[@]}"
  fi
}

# A jq function that maps one path, and the map as a JSON object
map_json="$(for old in "${olds[@]}"; do printf '%s\t%s\n' "$old" "${new[$old]}"; done |
  jq -Rn '[inputs | split("\t") | {key: .[0], value: .[1]}] | from_entries')"
JQ_RW='def rw: if type == "string" and startswith("/workspaces/") then
  ltrimstr("/workspaces/") as $r | ($r | split("/")[0]) as $h
  | if $m[$h] then "/workspaces/" + $m[$h] + $r[($h | length):] else . end
  else . end;'

# jq_file <file> <filter>: rewrite a JSON file in place, and keep its mode
jq_file() {
  local file=$1 filter=$2 out
  [[ -f "$file" ]] || return 0
  out="$(jq --argjson m "$map_json" "$JQ_RW $filter" "$file")"
  if cmp -s <(jq -S . "$file") <(jq -S . <<<"$out"); then
    echo "  no change: $file"
  elif [[ -n "$DRY" ]]; then
    echo "  would rewrite: $file"
    diff <(jq -S . "$file") <(jq -S . <<<"$out") | grep '^[<>]' | grep /workspaces/ | head -n 8 | sed 's/^/    /' || true
  else
    printf '%s\n' "$out" >"$file"
    echo "  rewrote: $file"
  fi
}

# Keys of .projects that two old paths would both map to would lose one entry
projects_keys='if .projects then
  (.projects | keys | map(rw) | (length != (unique | length))) as $clash
  | if $clash then error("two .projects keys map to the same path") else . end
  | .projects |= with_entries(.key |= rw) else . end'

echo "Map:"
for old in "${olds[@]}"; do echo "  /workspaces/$old -> /workspaces/${new[$old]}"; done

echo "Claude:"
rewrite_fields ~/.claude/projects ~/.claude/history.jsonl
jq_file ~/.claude/.claude.json "$projects_keys | if .githubRepoPaths then .githubRepoPaths |= map_values(map(rw)) else . end"
jq_file ~/.claude.json "$projects_keys"
move_dirs ~/.claude/projects claude_enc -workspaces- ''

echo "Codex:"
rewrite_fields ~/.codex/sessions ~/.codex/archived_sessions
sql=""
for old in "${olds[@]}"; do
  for col in "threads cwd" "project_roots path"; do
    set -- $col
    sql+="UPDATE $1 SET $2 = '/workspaces/${new[$old]}' || substr($2, length('/workspaces/$old') + 1)
      WHERE $2 = '/workspaces/$old' OR substr($2, 1, length('/workspaces/$old') + 1) = '/workspaces/$old/';"
  done
done
if [[ -n "$DRY" ]]; then
  echo "  threads to update: $(sqlite3 ~/.codex/state_5.sqlite "BEGIN; $sql SELECT total_changes(); ROLLBACK;")"
else
  echo "  threads updated: $(sqlite3 ~/.codex/state_5.sqlite "BEGIN; $sql SELECT total_changes(); COMMIT;")"
fi
toml_args=()
for old in "${olds[@]}"; do
  toml_args+=(-e "s#^\\[projects\\.\"/workspaces/$old\\([\"/]\\)#[projects.\"/workspaces/${new[$old]}\\1#")
done
if [[ -n "$DRY" ]]; then
  diff ~/.codex/config.toml <(sed "${toml_args[@]}" ~/.codex/config.toml) | grep '^>' | sed 's/^/  would set: /' || true
else
  sed -i "${toml_args[@]}" ~/.codex/config.toml
fi

echo "Pi:"
rewrite_fields ~/.pi/agent/sessions
jq_file ~/.pi/agent/trust.json 'with_entries(.key |= rw)'
move_dirs ~/.pi/agent/sessions pi_enc --workspaces- --
EOF
