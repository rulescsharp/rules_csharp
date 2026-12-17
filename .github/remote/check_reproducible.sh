#!/usr/bin/env bash
# Builds the given targets in two fresh output bases and fails if any assembly or pdb in a target configuration differs.
# Exec configuration tools are left out. Writes the digests to $1 so jobs on other OSes can compare them too.
set -euo pipefail
digests="$1"
shift
tmp="$(mktemp -d)"
for base in "$tmp/a" "$tmp/b"; do
  bazel --output_base="$base" build "$@"
  out="$(bazel --output_base="$base" info output_path)"
  for bin in "$out"/*/bin; do
    cfg="$(basename "$(dirname "$bin")")"
    case "$cfg" in *-exec*) continue ;; esac
    # Drop the cpu and the transition hash so the same configuration has one name on every OS.
    cfg="$(echo "$cfg" | sed -e 's/^[^-]*-//' -e 's/-ST-[0-9a-f]*$/-ST/')"
    (cd "$bin" && find . -type f \( -name '*.dll' -o -name '*.pdb' \) -not -path '*.runfiles/*' -exec shasum -a 256 {} + | sed "s|  \./|  $cfg/|")
  done | LC_ALL=C sort -k2 > "$base.sha256"
  bazel --output_base="$base" shutdown
done
cp "$tmp/a.sha256" "$digests"
diff "$tmp/a.sha256" "$tmp/b.sha256"
