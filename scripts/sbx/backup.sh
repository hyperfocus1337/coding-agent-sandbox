#!/usr/bin/env bash
# Back up and restore the shared folders of the agent-state kit with restic.
#
# Usage: backup.sh backup <sandbox>
#        backup.sh restore <sandbox> <folder|all> [snapshot]
#        backup.sh snapshots | check
#
# The shared folders are folders on the Mac that sbx mounts into each sandbox with the kit, see
# docs/guides/docker-sandboxes.md. `sbx inspect` gives them, so the sandbox must exist. restic
# runs in the restic/restic image, in the Docker on the Mac, with each folder mounted at
# /data/<name>. The name is the path of the folder below /home/agent with - for each /, such as
# .claude or .config-gh. So a snapshot does not name the folders on the Mac, and a restore also
# fills the new, empty folders that sbx makes after a move of this repository. Every snapshot
# holds the one path /data under one fixed host name, so `forget` keeps all snapshots in one
# group when the kit gets or loses a folder. The project folders are not in the backup.
#
# The repository is ~/Backups/coding-agent-sandbox-sbx, or SANDBOX_BACKUP_REPO. The password
# is config/.restic-password of the main checkout, or SANDBOX_BACKUP_PASSWORD_FILE. The first
# backup creates both. Without the password nobody can read the backups, so keep a copy
# elsewhere. The devcontainer has its own script and repository for its volumes,
# ../container/backup.sh, with the same password file.
#
# backup runs while the sandbox is up. A file that an agent writes during the backup, such as
# a SQLite database, can be stored half-written; the append-only session logs cannot. restore
# makes each folder equal to its copy in the snapshot (--delete removes files the snapshot does
# not have). For a sandbox that runs, it lists the agent sessions, asks, stops the sandbox, and
# starts it again after the restore. SANDBOX_CONFIRMED skips the question. When a restore
# fails, the sandbox stays stopped. All sandboxes with the kit share the folders: stop the
# other ones yourself. A Herdr on the Mac that has the sandbox as a machine connects again
# with `sbx exec`, which starts the sandbox during the restore, with herdr-core and no agent.
#
# Run via: just sbx backup, backups, restore, backup-check
set -euo pipefail

here="$(dirname "${BASH_SOURCE[0]}")"
git_dir="$(git -C "$here" rev-parse --path-format=absolute --git-common-dir)"
# Pinned, so that an image update does not change the repository format under us.
IMAGE="restic/restic:0.19.1"
REPO="${SANDBOX_BACKUP_REPO:-$HOME/Backups/coding-agent-sandbox-sbx}"
PASSWORD="${SANDBOX_BACKUP_PASSWORD_FILE:-$(dirname "$git_dir")/config/.restic-password}"

# Run restic on the repository. The docker run options come before --, restic's after.
# --no-cache: the container is removed after each run, and so would its cache be.
restic() {
  local options=()
  while [[ "$1" != -- ]]; do
    options+=("$1")
    shift
  done
  shift
  # Docker would create a missing file to mount as an empty directory.
  [[ -s "$PASSWORD" ]] || {
    echo "no restic password in $PASSWORD" >&2
    exit 1
  }
  docker run --rm -i --hostname coding-agent-sandbox \
    -v "$REPO:/repo" -v "$PASSWORD:/pass:ro" \
    -e RESTIC_REPOSITORY=/repo -e RESTIC_PASSWORD_FILE=/pass \
    "${options[@]}" "$IMAGE" --no-cache "$@"
}

# Prints the shared folders that the sandbox $1 mounts, one line each: the name in the snapshot,
# a tab, and the folder on the Mac.
# shortcut: the name is not reversible, .config/gh and .config-gh would get the same one. Change
# it when the kit gets two such paths.
folders() {
  sbx inspect "$1" --format json | jq -r '.mounts | to_entries[]
    | select(.key | startswith("/home/agent/"))
    | [(.key | ltrimstr("/home/agent/") | gsub("/"; "-")), .value] | @tsv'
}

backup() {
  local mounts=() name dir
  while IFS=$'\t' read -r name dir; do
    mounts+=(-v "$dir:/data/$name:ro")
  done < <(folders "${1?usage: backup.sh backup <sandbox>}")
  ((${#mounts[@]})) || {
    echo "no shared folders to back up: $1 has none, or does not exist" >&2
    exit 1
  }

  if [[ ! -f "$REPO/config" ]]; then
    mkdir -p "$REPO"
    if [[ ! -s "$PASSWORD" ]]; then
      (umask 077 && openssl rand -base64 32 >"$PASSWORD")
      echo "Created $PASSWORD. Keep a copy outside this machine." >&2
    fi
    restic -- init
  fi
  restic "${mounts[@]}" -- backup /data
  restic -- forget --keep-daily 7 --keep-weekly 4 --keep-monthly 6 --prune
}

restore() {
  local sandbox="${1?usage: backup.sh restore <sandbox> <folder|all> [snapshot]}"
  local folder="${2?usage: backup.sh restore <sandbox> <folder|all> [snapshot]}"
  local snapshot="${3:-latest}" listing id running sessions answer name dir
  local stored=() names=()
  local -A dirs=()
  while IFS=$'\t' read -r name dir; do
    dirs[$name]="$dir"
  done < <(folders "$sandbox")

  # One listing gives the snapshot id and its folders. Each restore then uses the id, so a
  # backup that runs in the meantime cannot change what `latest` means.
  listing="$(restic -- ls --json "$snapshot" /data)"
  id="$(jq -r 'select(.struct_type == "snapshot") | .id' <<<"$listing")"
  mapfile -t stored < <(jq -r 'select(.struct_type == "node" and .type == "dir"
        and (.path | test("^/data/[^/]+$"))) | .name' <<<"$listing")

  if [[ "$folder" == all ]]; then
    # A folder that the kit no longer has is in no sandbox, so it stays in the snapshot.
    for name in "${stored[@]}"; do
      [[ -z "${dirs[$name]:-}" ]] || names+=("$name")
    done
  else
    name="${folder#/home/agent/}"
    name="${name//\//-}"
    [[ " ${stored[*]} " == *" $name "* ]] || {
      echo "$name is not in snapshot $snapshot" >&2
      exit 1
    }
    [[ -n "${dirs[$name]:-}" ]] || {
      echo "$sandbox has no shared folder $name" >&2
      exit 1
    }
    names=("$name")
  fi

  running="$(sbx ls --format json |
    jq -r --arg name "$sandbox" 'any(.[]; .name == $name and .status == "running")')"
  if [[ "$running" == true ]]; then
    if [[ -z "${SANDBOX_CONFIRMED:-}" ]]; then
      sessions="$(bash "$here/agents.sh" "$sandbox")"
      [[ -z "$sessions" ]] || printf 'Agent sessions running in %s:\n%s\n' "$sandbox" "$sessions" >&2
      read -r -p "Stop the sandbox $sandbox for the restore? [y/N] " answer
      [[ "$answer" == [yY] ]] || exit 1
    fi
    sbx stop "$sandbox" >/dev/null
  fi

  for name in "${names[@]}"; do
    echo "Restoring $name from ${id:0:8}" >&2
    # macOS gives files the attribute com.apple.provenance, and the Docker mount shows it to
    # restic. restic cannot set it again on a read-only file, such as a git pack, and ends
    # with an error for it. The attribute holds no data of the agents.
    restic -v "${dirs[$name]}:/data/$name" -- \
      restore "$id:/data/$name" --target "/data/$name" --delete --exclude-xattr 'com.apple.*'
  done

  # sbx has no start command: an exec starts a stopped sandbox.
  [[ "$running" != true ]] || sbx exec "$sandbox" true >/dev/null
}

command="${1?usage: backup.sh backup|restore|snapshots|check ...}"
shift
case "$command" in
  backup) backup "$@" ;;
  restore) restore "$@" ;;
  snapshots | check) restic -- "$command" ;;
  *)
    echo "unknown command: $command" >&2
    exit 2
    ;;
esac
