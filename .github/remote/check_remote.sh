#!/usr/bin/env bash
# Runs bazel with the remote_ci config and fails if any spawn ran anywhere but the remote worker.
# Usage: check_remote.sh [--all-cached] LOG bazel_command target...
# With --all-cached it fails unless every spawn that is not internal is a remote cache hit.
set -euo pipefail
all_cached=0
if [[ $1 == --all-cached ]]; then
  all_cached=1
  shift
fi
log=$1
shift
rc="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/remote.bazelrc"
bazel --bazelrc="$rc" "$1" --config=remote_ci "${@:2}" 2>&1 | tee "$log"
# Only the last process summary counts.
summary=$(grep -E '^INFO: [0-9]+ process(es)?:' "$log" | tail -1)
echo "$summary"
if ((all_cached)); then
  # Each entry after the colon must be a remote cache hit or internal.
  if echo "$summary" | sed -E 's/^INFO: [0-9]+ process(es)?://' | tr ',' '\n' | grep -Evq '^ *[0-9]+ (remote cache hit|internal)\.? *$'; then
    echo "some spawns were not remote cache hits" >&2
    exit 1
  fi
  echo "$summary" | grep -q ' remote cache hit'
  exit 0
fi
# A spawn served from the remote cache shows up as "remote cache hit", which also matches
# " remote". CI starts with an empty cache, so the job's run executes on the worker.
# A disk cache hit means the spawn never reached the server, so it fails too.
if echo "$summary" | grep -Eq 'local|worker|sandbox|processwrapper|disk cache'; then
  echo "some spawns did not run remotely" >&2
  exit 1
fi
echo "$summary" | grep -q ' remote'
