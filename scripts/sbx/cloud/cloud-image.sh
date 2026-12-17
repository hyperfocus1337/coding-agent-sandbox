#!/usr/bin/env bash
# Build the cloud template and push it to a registry, for `just sbx cloud create`.
#
# Usage: cloud-image.sh <image> <python image> <agent tag>
#
# The cloud takes an image of at most 3 GiB compressed. So the cloud template builds
# Dockerfile.agent on the python image, without the large tools of Dockerfile.extras, and then
# Dockerfile.sbx on that. The python image is the local one, or the one of GHCR when Docker has
# none.
#
# The size check: docker shows no compressed size, so the script first pushes the template as the
# size-check tag of the same repository and adds up the compressed layer sizes of that manifest.
# Above 2.9 GiB it stops, and the real tag stays as it was. The margin is for the packages that
# a rebuild resolves again, such as the conda dependencies, and for a stale python image of GHCR,
# which is above 5 GiB. Below the limit, the push of the real tag sends only the manifest.
#
# docker sends only the layers that the registry does not have, so a push that stops goes on at
# the next run. A push to a repository that does not exist creates it with the default visibility
# of the account, which can be public: create the repository as private first.
#
# Run via: just sbx cloud image
set -euo pipefail

usage="usage: $(basename "$0") <image> <python image> <agent tag>"
image="${1?$usage}"
base="${2?$usage}"
agent="${3?$usage}"
root="$(cd "$(dirname "$0")/../../.." && pwd)"
# 2.9 GiB in bytes
limit=3113851289

if [[ -z "$image" ]]; then
  echo "Set SBX_CLOUD_IMAGE in .env. See docs/sandboxes/cloud.md." >&2
  exit 1
fi

docker build --build-arg BASE_IMAGE="$base" --tag "$agent" --file "$root/Dockerfile.agent" "$root"
docker build --build-arg BASE_IMAGE="$agent" --tag "$image" --file "$root/Dockerfile.sbx" "$root"

# The tag is after the last colon of the last path part. A name without a tag is :latest.
repo="$image"
if [[ "${image##*/}" == *:* ]]; then repo="${image%:*}"; fi
check="$repo:size-check"
docker tag "$image" "$check"
docker push "$check"
bytes="$(docker buildx imagetools inspect --raw "$check" | jq -e '[.layers[].size] | add')"
docker image rm "$check" >/dev/null
gib="$(awk -v b="$bytes" 'BEGIN { printf "%.2f", b / 1073741824 }')"
if ((bytes > limit)); then
  echo "The template is $gib GiB compressed, above 2.9 GiB, so $image is not pushed." >&2
  echo "See the size section of docs/sandboxes/cloud.md." >&2
  exit 1
fi
echo "The template is $gib GiB compressed."
docker push "$image"
echo "Run: just sbx cloud create <name> [folder]"
