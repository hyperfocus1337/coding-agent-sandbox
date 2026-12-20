#!/usr/bin/env bash
# The template of a registry, for create.sh and pull.sh. Source this file.
# The caller sets PROG, the name that an error message starts with.

# Print a registry image at the digest that its tag has now: <repository>@<digest>. docker reads
# the digest with its registry login. A later push to the tag does not change what the caller
# takes.
pin_template() {
  local image="$1" digest repo
  if ! digest="$(docker buildx imagetools inspect "$image" --format '{{.Manifest.Digest}}')"; then
    echo "$PROG: docker cannot read $image. See docs/sandboxes/template.md." >&2
    return 1
  fi
  # The tag is after the last colon of the last path part. A name without a tag is :latest.
  repo="$image"
  if [[ "${image##*/}" == *:* ]]; then repo="${image%:*}"; fi
  echo "$repo@$digest"
}
