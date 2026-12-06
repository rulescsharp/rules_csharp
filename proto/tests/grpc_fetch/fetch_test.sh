#!/usr/bin/env bash
# Fetches Grpc.Tools through the grpc extension the way a user would, outside
# the rules_csharp_proto workspace, with a fresh repository cache.
#
# Usage: proto/tests/grpc_fetch/fetch_test.sh (from the rules_csharp checkout)
#
# 1. With use_public_sources = False and no mirror_urls, the fetch fails and
#    says how to provide the plugin.
# 2. With use_public_sources = False, a mirror without the package fails
#    instead of falling back to nuget.org.
# 3. With use_public_sources = False, a file mirror that serves the package at
#    its root passes, and so does one laid out as a NuGet flat container.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
version=2.85.0
sha256=122c2e9a0f73b06a77f51b1753fee810eaa72966a798887cb43fd9aa7a42b6ed
nupkg="grpc.tools.${version}.nupkg"

tmp="$(mktemp -d "${TMPDIR:-/tmp}/grpc fetch %.XXXXXX")"
work="$tmp/ws"
cleanup() {
  (cd "$work" 2>/dev/null && bazel shutdown >/dev/null 2>&1) || true
  chmod -R u+w "$tmp" 2>/dev/null || true
  rm -rf "$tmp"
}
trap cleanup EXIT
mkdir -p "$work" "$tmp/empty" "$tmp/flat/grpc.tools/$version" "$tmp/root"

# The package itself comes from the shared repository cache, or nuget.org once.
cache="$(cd "$repo_root/proto" && bazel info repository_cache 2>/dev/null)"
cached="$cache/content_addressable/sha256/$sha256/file"
if [[ -f "$cached" ]]; then
  cp "$cached" "$tmp/root/$nupkg"
else
  curl -fsSL -o "$tmp/root/$nupkg" "https://api.nuget.org/v3-flatcontainer/grpc.tools/$version/$nupkg"
fi
echo "$sha256  $tmp/root/$nupkg" | sha256sum -c - >/dev/null
cp "$tmp/root/$nupkg" "$tmp/flat/grpc.tools/$version/$nupkg"

file_url() {
  python3 -c 'import pathlib, sys; print(pathlib.Path(sys.argv[1]).as_uri())' "$1"
}

write_module() {
  cat >"$work/MODULE.bazel" <<MOD
bazel_dep(name = "rules_csharp", version = "0.0.0")
bazel_dep(name = "rules_csharp_proto", version = "0.0.0")
local_path_override(module_name = "rules_csharp", path = "$repo_root")
local_path_override(module_name = "rules_csharp_proto", path = "$repo_root/proto")

grpc = use_extension("@rules_csharp_proto//csharp:extensions.bzl", "grpc")
grpc.tools(
    mirror_urls = [$1],
    use_public_sources = False,
)
use_repo(grpc, "grpc_csharp_plugin")
MOD
}

fetch() {
  (cd "$work" && bazel --output_base="$tmp/out" fetch --lockfile_mode=off \
    --repository_cache="$tmp/cache" --repo=@grpc_csharp_plugin "$@")
}

write_module ""
if fetch >"$tmp/log" 2>&1; then
  echo "FAIL: fetch with no mirror and no public sources passed" >&2
  exit 1
fi
grep -q "has no mirror_urls" "$tmp/log" || { cat "$tmp/log" >&2; echo "FAIL: no mirror error" >&2; exit 1; }
grep -q "grpc_toolchain_type" "$tmp/log" || { cat "$tmp/log" >&2; echo "FAIL: error does not name the toolchain type" >&2; exit 1; }
echo "PASS 1: no mirror fails and says how to provide the plugin"

write_module "\"$(file_url "$tmp/empty")\""
if fetch >"$tmp/log" 2>&1; then
  echo "FAIL: fetch from an empty mirror passed" >&2
  exit 1
fi
if grep -q "api.nuget.org" "$tmp/log"; then
  cat "$tmp/log" >&2
  echo "FAIL: fell back to nuget.org" >&2
  exit 1
fi
echo "PASS 2: empty mirror fails without nuget.org"

for layout in root flat; do
  rm -rf "$tmp/cache"
  write_module "\"$(file_url "$tmp/$layout")/\""
  fetch >"$tmp/log" 2>&1 || { cat "$tmp/log" >&2; echo "FAIL: fetch from $layout mirror" >&2; exit 1; }
done
echo "PASS 3: root and flat container mirrors fetch"
