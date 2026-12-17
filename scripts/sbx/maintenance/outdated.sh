#!/usr/bin/env bash
# Tell whether the registry has a newer template than the one of the sandbox.
#
# Usage: outdated.sh <name>
#
# create.sh writes the template of each new sandbox to
# ~/.local/state/coding-agent-sandbox/template/<name>: the image and the digest that its tag had
# at the create. This reads the digest that the tag has now, with the registry login of docker,
# and compares the two. It does not start a stopped sandbox.
#
# The first word of the answer:
#   current    the sandbox has the newest template
#   outdated   the registry has a newer template, and a new sandbox gets it
#   local      the template is not from a registry, so there is no newer one to find
#   missing    the sandbox does not exist
#
# The status is 0 for each answer, and 1 when docker cannot read the registry.
#
# Run via: just sbx outdated
set -euo pipefail

name="${1?usage: outdated.sh <name>}"

if ! sbx ls --format json | jq -e --arg name "$name" 'any(.name == $name)' >/dev/null; then
  echo "missing: the sandbox $name does not exist."
  exit 0
fi

image=""
digest=""
record="$HOME/.local/state/coding-agent-sandbox/template/$name"
if [[ -f "$record" ]]; then read -r image digest <"$record" || true; fi
if [[ -z "$digest" ]]; then
  echo "local: the template of $name is not from a registry. See docs/sandboxes/template.md."
  exit 0
fi

if ! now="$(docker buildx imagetools inspect "$image" --format '{{.Manifest.Digest}}')"; then
  echo "outdated.sh: docker cannot read $image." >&2
  exit 1
fi
if [[ "$now" == "$digest" ]]; then
  echo "current: $name has the newest $image."
else
  echo "outdated: the registry has a newer $image. Get it with: cbx --recreate"
fi
