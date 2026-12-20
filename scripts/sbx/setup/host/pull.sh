#!/usr/bin/env bash
# Get the template of a registry into sbx, while the sandbox stays as it is.
#
# Usage: pull.sh <name> <image> <local image>
#
# `cbx --recreate` runs this before it removes the sandbox, so the sandbox is not missing for
# the time of a pull. sbx has no command that only pulls a template: it pulls one when it creates
# a sandbox. So this creates the sandbox <name>-pull from the image at the digest that its tag
# has now, without the kit and without folders, and removes it. sbx keeps the template, and the
# create that follows finds it there. When sbx has the template already, this takes about 20
# seconds.
#
# sbx also keeps a tag sandbox-kit-assembled:<hash> for the same image, which uses no more disk.
#
# The local image has no registry, so there is nothing to do for it.
#
# Run via: just sbx pull-template
set -euo pipefail

PROG="$(basename "$0" .sh)"
usage="usage: $PROG <name> <image> <local image>"
name="${1?$usage}"
image="${2?$usage}"
local_image="${3?$usage}"

[[ "$image" != "$local_image" ]] || exit 0

# shellcheck source-path=SCRIPTDIR
. "$(dirname "${BASH_SOURCE[0]}")/template.sh"
template="$(pin_template "$image")"

# The trap removes this sandbox, so it must be one that this script made.
scratch="$name-pull"
if sbx ls --format json | jq -e --arg name "$scratch" 'any(.name == $name)' >/dev/null; then
  echo "$PROG: the sandbox $scratch exists. Remove it first: sbx rm $scratch" >&2
  exit 1
fi
trap 'sbx rm --force "$scratch" >/dev/null 2>&1 || true' EXIT

echo "$PROG: sbx gets $template. The sandbox $name stays as it is." >&2
# 2 CPUs and 2 GiB, because this sandbox exists next to the sandbox of the recipes.
sbx --no-input create --pull missing --template "$template" --name "$scratch" \
  --cpus 2 --memory 2g shell
