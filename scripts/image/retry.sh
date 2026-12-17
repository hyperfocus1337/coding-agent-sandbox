#!/bin/sh
# Run a command again when it fails, for an image build step that reads from the network.
#
# Usage: retry <command> [argument...]
#
# It runs the command at most 5 times and waits 30 seconds after each failure, so a registry
# or an apt repository that is wrong for less than 2 minutes does not fail the build. After the
# last failure it exits with the status of the command.
#
# The Dockerfiles use it for `apt-get update`. A curl download has the --retry option of curl.
set -eu

attempts=5
attempt=1
while :; do
  "$@" && exit 0
  status=$?
  if [ "$attempt" -ge "$attempts" ]; then
    echo "retry: '$*' failed $attempt times" >&2
    exit "$status"
  fi
  echo "retry: '$*' failed, attempt $attempt of $attempts. The next attempt is in 30 seconds." >&2
  attempt=$((attempt + 1))
  sleep 30
done
