#!/usr/bin/env bash
# Back up and restore the named config volumes of the devcontainer with restic.
#
# Usage: backup.sh backup <volume>...
#        backup.sh restore <container> <volume|all> [snapshot]
#        backup.sh snapshots | check
#
# restic runs in the restic/restic image, with each volume mounted at /data/<volume>.
# Every snapshot holds the one path /data under one fixed host name, so `forget` keeps
# all snapshots in one group when a volume is added or removed. The repository folders
# under /workspaces are bind mounts and not volumes, so they are not in the backup.
#
# The repository is ~/Backups/coding-agent-sandbox, or SANDBOX_BACKUP_REPO. The password
# is config/.restic-password, or SANDBOX_BACKUP_PASSWORD_FILE. The first backup creates
# both. Without the password nobody can read the backups, so keep a copy elsewhere.
#
# backup runs while the container is up. A file that an agent writes during the backup,
# such as a SQLite database, can be stored half-written; the append-only session logs
# cannot. restore stops the container through confirm-kill.sh, makes each volume equal
# to its copy in the snapshot (--delete removes files the snapshot does not have), and
# starts the container again when it ran before. When a restore fails, the container
# stays stopped.
#
# Run from the repository root via: just backup, backups, restore, backup-check
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# Pinned, so that an image update does not change the repository format under us.
IMAGE="restic/restic:0.19.1"
# Editor server binaries, which the editors download again on the next connection. The docker
# sidecar regenerates its certificates, and its daemon state is live: a restore while the
# sidecar runs would leave it inconsistent.
SKIP=" coding-agent-sandbox-cursor-state coding-agent-sandbox-vscode-state coding-agent-sandbox-docker-certs coding-agent-sandbox-docker-data "
REPO="${SANDBOX_BACKUP_REPO:-$HOME/Backups/coding-agent-sandbox}"
PASSWORD="${SANDBOX_BACKUP_PASSWORD_FILE:-$ROOT/config/.restic-password}"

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

backup() {
  local mounts=() volume
  for volume in "$@"; do
    [[ "$SKIP" == *" $volume "* ]] || mounts+=(-v "$volume:/data/$volume:ro")
  done
  ((${#mounts[@]})) || {
    echo "no volumes to back up" >&2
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
  local container="${1?usage: backup.sh restore <container> <volume|all> [snapshot]}"
  local volume="${2?usage: backup.sh restore <container> <volume|all> [snapshot]}"
  local snapshot="${3:-latest}" listing id running
  local stored=() volumes=()

  # One listing gives the snapshot id and its volumes. Each restore then uses the id,
  # so a backup that runs in the meantime cannot change what `latest` means.
  listing="$(restic -- ls --json "$snapshot" /data)"
  id="$(jq -r 'select(.struct_type == "snapshot") | .id' <<<"$listing")"
  mapfile -t stored < <(jq -r 'select(.struct_type == "node" and .type == "dir"
        and (.path | test("^/data/[^/]+$"))) | .name' <<<"$listing")

  if [[ "$volume" == all ]]; then
    volumes=("${stored[@]}")
  else
    [[ "$volume" == coding-agent-sandbox-* ]] || volume="coding-agent-sandbox-$volume"
    [[ " ${stored[*]} " == *" $volume "* ]] || {
      echo "$volume is not in snapshot $snapshot" >&2
      exit 1
    }
    volumes=("$volume")
  fi

  bash "$ROOT/scripts/container/confirm-kill.sh" "$container"
  running="$(docker inspect -f '{{.State.Running}}' "$container" 2>/dev/null || true)"
  [[ "$running" != true ]] || docker stop "$container" >/dev/null

  for volume in "${volumes[@]}"; do
    echo "Restoring $volume from ${id:0:8}" >&2
    restic -v "$volume:/data/$volume" -- \
      restore "$id:/data/$volume" --target "/data/$volume" --delete
  done

  [[ "$running" != true ]] || docker start "$container" >/dev/null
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
