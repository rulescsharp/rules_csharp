#!/usr/bin/env bash
# Downloads the pinned NativeLink binary and starts it with .github/remote/nativelink.json5.
# Usage: start_nativelink.sh WORK_DIR
set -euo pipefail
work=$1
repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
curl -fsSLo "$work/nativelink.tar.gz" \
  https://github.com/TraceMachina/nativelink/releases/download/v1.9.3/nativelink-1.9.3-x86_64-unknown-linux-musl.tar.gz
echo "6eae087f7462f4d798cda01ffb8c543d3a45ff6618f170099fe97df77d1a8846  $work/nativelink.tar.gz" | sha256sum -c
tar -xzf "$work/nativelink.tar.gz" -C "$work" nativelink
"$work/nativelink" "$repo/.github/remote/nativelink.json5" > "$work/nativelink.log" 2>&1 &
echo $! > "$work/nativelink.pid"
for _ in $(seq 30); do
  if (exec 3<>/dev/tcp/127.0.0.1/50051) 2>/dev/null; then exit 0; fi
  sleep 1
done
cat "$work/nativelink.log"
exit 1
