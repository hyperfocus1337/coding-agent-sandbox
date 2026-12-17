#!/usr/bin/env bash
# Create a sandbox in the cloud of Docker Sandboxes, move the sandbox there, and take a
# repository to a cloud sandbox and back.
#
# Usage: cloud.sh create <name> <image> [folder]
#        cloud.sh move <name> [folder]
#        cloud.sh push <name> <folder>
#        cloud.sh fetch <name> <folder>
#
# A cloud sandbox has no folder of the Mac: not the folders of the mount list, and not the
# shared folders of the kit. `sbx move` takes only the disk of the sandbox. So a cloud sandbox
# starts with no repository and no agent login. The logins are in the secret store of the
# cloud, see docs/sandboxes/cloud.md.
#
# push takes the repository that holds <folder> to /home/agent/workspace/<repository> as a git
# bundle: one file with the branches, the tags, HEAD and their commits. `sbx --cloud cp` drops
# the permissions and the symbolic links, so a copy of the folder shows each script as changed.
# These stay on the Mac: changes that are not in a commit, ignored files such as .env, and each
# other ref, such as a stash or the snapshot of the work tree that a tool keeps.
#
# The clone gets the user.name and user.email of the repository on the Mac: the cloud sandbox
# has no git identity, and git refuses a commit without one. It also gets lfs.fetchexclude=*.
# The cloud has no login for a Git LFS server, and the checkout fails when it cannot get a file.
# With that setting, an LFS file is its pointer.
#
# fetch brings the branches of that clone back as refs/remotes/cloud-<name>/<branch>, and its
# HEAD as refs/remotes/cloud-<name>/HEAD, so the commits on a detached HEAD come back too. It
# changes no branch and no file of the repository on the Mac.
#
# create and move make the bundle before they start: a cloud sandbox costs money while it runs,
# and a move stops the local sandbox. So a folder outside a repository, or a repository without
# a commit, stops them first. SBX_CLOUD_TTL is the time that the new sandbox runs, such as 30m
# or 2h. Without it the server takes its default, 1 hour.
#
# create starts the sandbox from an image in a registry that the cloud can pull. The cloud pulls
# a private repository of Docker Hub with the Docker account of `sbx login`. The sandbox gets 4
# CPUs and 8 GiB of memory, the shape `medium` of `sbx --cloud create --help`.
#
# create then applies the agent config: it clones the chezmoi source of SBX_CLOUD_CONFIG to
# /home/agent/coding-agent-config and runs `chezmoi apply` on it, as `just chezmoi` of that
# repository does. The URL must be public, because the cloud sandbox has no login for GitHub. An
# empty SBX_CLOUD_CONFIG skips the step. A failure only warns, because the sandbox runs already.
#
# Run via: just sbx cloud create, cloud move, cloud push or cloud fetch
set -euo pipefail

PROG="$(basename "$0" .sh)"
usage="usage: $PROG create <name> <image> [folder] | move <name> [folder] | push|fetch <name> <folder>"
action="${1?$usage}"
name="${2?$usage}"
workspace=/home/agent/workspace
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# Print the top folder of the repository that holds a folder. No folder gives an empty line.
repo_of() {
  [[ -n "$1" ]] || return 0
  git -C "$1" rev-parse --show-toplevel 2>/dev/null || {
    echo "$1 is not in a git repository." >&2
    return 1
  }
}

# Make the bundle of a repository, and warn about what stays on the Mac. No repository: no work.
bundle() {
  local repo="$1"
  [[ -n "$repo" ]] || return 0
  git -C "$repo" rev-parse --verify --quiet HEAD >/dev/null || {
    echo "$repo has no commit to take to the cloud." >&2
    return 1
  }
  if [[ -n "$(git -C "$repo" status --porcelain)" ]]; then
    echo "Warning: $repo has changes that are not in a commit. They stay on the Mac." >&2
  fi
  if git -C "$repo" grep -q 'filter=lfs' HEAD -- ':(glob)**/.gitattributes'; then
    echo "Warning: $repo has Git LFS files. In the cloud they are pointers, not the files." >&2
  fi
  git -C "$repo" bundle create --quiet "$tmp/$(basename "$repo").bundle" --branches --tags HEAD
}

# Clone the agent config in the sandbox and apply it. No URL: no work.
config() {
  local url="$1"
  [[ -n "$url" ]] || return 0
  # The sh in the sandbox expands the words: the URL, then the folder.
  # shellcheck disable=SC2016
  if sbx --cloud exec "$name" sh -c \
    'git clone --quiet "$1" "$2" && chezmoi apply --safe=false --force --no-tty --source "$2" --destination "$HOME"' \
    sh "$url" /home/agent/coding-agent-config; then
    echo "The agent config of $url is in the cloud sandbox $name"
  else
    echo "Warning: the agent config of $url did not apply in the cloud sandbox $name." >&2
  fi
}

# Take the bundle of a repository to the sandbox, and clone it there.
send() {
  local repo="$1" base key value options=(-c "lfs.fetchexclude=*")
  [[ -n "$repo" ]] || return 0
  base="$(basename "$repo")"
  for key in user.name user.email; do
    value="$(git -C "$repo" config "$key" || true)"
    [[ -z "$value" ]] || options+=(-c "$key=$value")
  done
  sbx --cloud cp "$tmp/$base.bundle" "$name:/tmp/$base.bundle"
  # The sh in the sandbox expands the words: the bundle, the folder, then the options.
  # shellcheck disable=SC2016
  sbx --cloud exec "$name" sh -c \
    'bundle="$1" folder="$2"; shift 2; git clone --quiet "$@" "$bundle" "$folder" && rm "$bundle"' \
    sh "/tmp/$base.bundle" "$workspace/$base" "${options[@]}"
  echo "$repo is in the cloud sandbox $name, at $workspace/$base"
}

# shortcut: the clone has the name of the repository folder, so a fetch into another repository
# with that name gets the commits of the first one, in refs/remotes/cloud-<name> only. Keep a
# mark of the repository in the clone when two such repositories use one sandbox.
fetch() {
  local repo="$1" base
  base="$(basename "$repo")"
  if [[ -n "$(sbx --cloud exec "$name" git -C "$workspace/$base" status --porcelain)" ]]; then
    echo "Warning: $workspace/$base has changes that are not in a commit. They stay in the cloud." >&2
  fi
  sbx --cloud exec "$name" git -C "$workspace/$base" bundle create --quiet \
    "/tmp/$base.bundle" --branches HEAD
  sbx --cloud cp "$name:/tmp/$base.bundle" "$tmp/$base.bundle"
  git -C "$repo" fetch "$tmp/$base.bundle" "+refs/heads/*:refs/remotes/cloud-$name/*" \
    "+HEAD:refs/remotes/cloud-$name/HEAD"
}

# An unset SBX_CLOUD_TTL gives no words, so the server takes its default.
case "$action" in
  create)
    image="${3?$usage}"
    if [[ -z "$image" ]]; then
      echo "Set SBX_CLOUD_IMAGE in .env. See docs/sandboxes/cloud.md." >&2
      exit 1
    fi
    repo="$(repo_of "${4:-}")"
    bundle "$repo"
    sbx --cloud create --name "$name" --image-ref "$image" --cpus 4 --memory 8g \
      ${SBX_CLOUD_TTL:+--ttl "$SBX_CLOUD_TTL"}
    send "$repo"
    config "${SBX_CLOUD_CONFIG-}"
    ;;
  move)
    repo="$(repo_of "${3:-}")"
    bundle "$repo"
    sbx move "$name" --to cloud --name "$name" ${SBX_CLOUD_TTL:+--ttl "$SBX_CLOUD_TTL"}
    send "$repo"
    ;;
  push)
    repo="$(repo_of "${3?$usage}")"
    bundle "$repo"
    send "$repo"
    ;;
  fetch)
    repo="$(repo_of "${3?$usage}")"
    fetch "$repo"
    ;;
  *)
    echo "$usage" >&2
    exit 2
    ;;
esac
