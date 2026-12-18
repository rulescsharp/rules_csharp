#!/usr/bin/env bash
# Builds one synthetic solution with Bazel and with dotnet build and prints the median times as a markdown table.
# Both sides use the toolchain's SDK through bazel run @rules_csharp//csharp:dotnet, so no installed .NET is needed.
# Usage: compare_dotnet_build.sh [-n LIBRARIES] [-r RUNS] [-c REMOTE_CACHE] [-t MAX_RATIO]
# The solution has LIBRARIES libraries in a chain (lib2 references lib1 and so on), an app that references
# every library and a test that references the last one. The edits change lib1, the deepest library.
# With -c URL, the cached cold build uses --remote_cache=URL (instance main) instead of --disk_cache and fails
# unless every non-internal spawn is a remote cache hit. With -t MAX_RATIO, exits nonzero if the cached cold
# median divided by the dotnet cold median exceeds MAX_RATIO.
set -euo pipefail
n=8
runs=3
remote_cache=""
max_ratio=""
while getopts n:r:c:t: opt; do
  case $opt in
    n) n=$OPTARG ;;
    r) runs=$OPTARG ;;
    c) remote_cache=$OPTARG ;;
    t) max_ratio=$OPTARG ;;
    *) exit 2 ;;
  esac
done
repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
work=$(mktemp -d)
ws="$work/ws"
mkdir -p "$ws"
cleanup() {
  (cd "$ws" && "$work/dotnet" build-server shutdown > /dev/null 2>&1 || true)
  (cd "$ws" && bazel clean --expunge > /dev/null 2>&1 || true)
  rm -rf "$work"
}
trap cleanup EXIT

# The library sources. Each library has three classes, and Chain.Value calls the previous library.
for i in $(seq "$n"); do
  d="$ws/lib$i"
  mkdir -p "$d"
  if ((i == 1)); then
    prev="0"
  else
    prev="Lib$((i - 1)).Chain.Value(x)"
  fi
  cat > "$d/Chain.cs" <<CS
namespace Lib$i;

public static class Chain
{
    public static int Value(int x)
    {
        return $prev + Body.Step(x);
    }
}
CS
  cat > "$d/Body.cs" <<CS
namespace Lib$i;

public static class Body
{
    public static int Step(int x)
    {
        return x + 0;
    }
}
CS
  cat > "$d/Model.cs" <<CS
namespace Lib$i;

public sealed record Item(string Name, int Count)
{
    public string Describe() => Name + ":" + Count;
}
CS
  refs=""
  deps=""
  if ((i > 1)); then
    refs="    <ProjectReference Include=\"../lib$((i - 1))/lib$((i - 1)).csproj\" />"
    deps="    deps = [\"//lib$((i - 1))\"],"
  fi
  cat > "$d/lib$i.csproj" <<XML
<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <TargetFramework>net10.0</TargetFramework>
  </PropertyGroup>
  <ItemGroup>
$refs
  </ItemGroup>
</Project>
XML
  cat > "$d/BUILD.bazel" <<BZL
load("@rules_csharp//csharp:defs.bzl", "csharp_library")

csharp_library(
    name = "lib$i",
    srcs = glob(["*.cs"]),
    target_framework = "net10.0",
    visibility = ["//visibility:public"],
$deps
)
BZL
done

app_refs=""
app_deps=""
app_sum="0"
for i in $(seq "$n"); do
  app_refs+="    <ProjectReference Include=\"../lib$i/lib$i.csproj\" />"$'\n'
  app_deps+="        \"//lib$i\","$'\n'
  app_sum+=" + Lib$i.Chain.Value(1)"
done
mkdir -p "$ws/app" "$ws/test"
cat > "$ws/app/Program.cs" <<CS
System.Console.WriteLine($app_sum);
CS
cat > "$ws/test/Test.cs" <<CS
return Lib$n.Chain.Value(1) == $n ? 0 : 1;
CS
for p in app test; do
  ref="$app_refs"
  dep="$app_deps"
  rule=csharp_binary
  if [[ $p == test ]]; then
    ref="    <ProjectReference Include=\"../lib$n/lib$n.csproj\" />"
    dep="        \"//lib$n\","
    rule=csharp_test
  fi
  cat > "$ws/$p/$p.csproj" <<XML
<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <OutputType>Exe</OutputType>
    <TargetFramework>net10.0</TargetFramework>
  </PropertyGroup>
  <ItemGroup>
$ref
  </ItemGroup>
</Project>
XML
  cat > "$ws/$p/BUILD.bazel" <<BZL
load("@rules_csharp//csharp:defs.bzl", "$rule")

$rule(
    name = "$p",
    srcs = glob(["*.cs"]),
    target_framework = "net10.0",
    deps = [
$dep
    ],
)
BZL
done

{
  echo "<Solution>"
  for i in $(seq "$n"); do echo "  <Project Path=\"lib$i/lib$i.csproj\" />"; done
  echo "  <Project Path=\"app/app.csproj\" />"
  echo "  <Project Path=\"test/test.csproj\" />"
  echo "</Solution>"
} > "$ws/bench.slnx"
cat > "$ws/MODULE.bazel" <<BZL
bazel_dep(name = "rules_csharp", version = "0.0.0")
local_path_override(
    module_name = "rules_csharp",
    path = "$repo",
)

csharp = use_extension("@rules_csharp//csharp:extensions.bzl", "csharp")
use_repo(csharp, "dotnet_toolchains")

register_toolchains("@dotnet_toolchains//:all")
BZL
cp "$repo/.bazelversion" "$ws/.bazelversion"
echo "common --lockfile_mode=off" > "$ws/.bazelrc"
cd "$ws"

# A launcher for the toolchain's dotnet that runs without Bazel, so Bazel is not part of the dotnet timings.
bazel run @rules_csharp//csharp:dotnet --script_path="$work/dotnet" > "$work/setup.log" 2>&1 || { cat "$work/setup.log"; exit 1; }
dotnet="$work/dotnet"
bazel_version=$(bazel --version)
sdk_version=$("$dotnet" --version)

# Runs a command and sets ms to its wall time in milliseconds.
ms=0
timed() {
  local start
  start=$(date +%s%N)
  "$@" > "$work/last.log" 2>&1 || { cat "$work/last.log"; exit 1; }
  ms=$((($(date +%s%N) - start) / 1000000))
}

# The median of the arguments, in milliseconds, and a seconds formatter.
median_ms() {
  printf '%s\n' "$@" | sort -n | awk '{ v[NR] = $1 } END { m = NR % 2 ? v[(NR + 1) / 2] : (v[NR / 2] + v[NR / 2 + 1]) / 2; printf "%.0f", m }'
}
fmt_s() {
  awk -v m="$1" 'BEGIN { printf "%.2f s", m / 1000 }'
}

assert_all_remote_cached() {
  local summary
  summary=$(grep -E '^INFO: [0-9]+ process(es)?:' "$work/last.log" | tail -1 || true)
  if [[ -z $summary ]] || echo "$summary" | sed -E 's/^INFO: [0-9]+ process(es)?://' | tr ',' '\n' | grep -Evq '^ *[0-9]+ (remote cache hit|internal)\.? *$' || ! echo "$summary" | grep -q ' remote cache hit'; then
    echo "expected all spawns to be remote cache hits, got: $summary" >&2
    cat "$work/last.log" >&2
    exit 1
  fi
}

edit=0
edit_body() {
  edit=$((edit + 1))
  sed -i -E "s/return x \+ [0-9]+;/return x + $edit;/" lib1/Body.cs
}
edit_signature() {
  edit=$((edit + 1))
  sed -i -E "/Added[0-9]+/d" lib1/Model.cs
  echo "public static class Added$edit { public static int Get() => $edit; }" >> lib1/Model.cs
}

dotnet_build() { "$dotnet" build bench.slnx --no-restore; }
dotnet_cold() {
  rm -rf ./*/bin ./*/obj
  "$dotnet" restore bench.slnx > /dev/null
  "$dotnet" build-server shutdown > /dev/null
}
bazel_build() { bazel build //... "$@"; }
bazel_cold() {
  bazel clean > /dev/null 2>&1
  bazel shutdown
}

# Measures one side. $1 is dotnet or bazel and the rest are build flags. One untimed build comes first.
declare -A results
measure() {
  local side=$1 cold=() noop=() body=() sig=()
  "${side}_cold"
  timed "${side}_build" "${@:2}"
  for _ in $(seq "$runs"); do
    "${side}_cold"
    timed "${side}_build" "${@:2}"
    cold+=("$ms")
    timed "${side}_build" "${@:2}"
    noop+=("$ms")
    edit_body
    timed "${side}_build" "${@:2}"
    body+=("$ms")
    edit_signature
    timed "${side}_build" "${@:2}"
    sig+=("$ms")
  done
  results[$side.cold]=$(median_ms "${cold[@]}")
  results[$side.noop]=$(median_ms "${noop[@]}")
  results[$side.body]=$(median_ms "${body[@]}")
  results[$side.sig]=$(median_ms "${sig[@]}")
}

measure dotnet
"$dotnet" build-server shutdown > /dev/null
measure bazel --disk_cache=

if [[ -n $remote_cache ]]; then
  cache_label="Cold with a warm remote cache"
  cache_flags=(--remote_cache="$remote_cache" --remote_instance_name=main --disk_cache=)
else
  cache_label="Cold with a warm disk cache"
  cache_flags=(--disk_cache="$work/disk_cache")
fi

# Fills the cache, then times clean builds that read from it.
bazel_cold
timed bazel_build "${cache_flags[@]}"
cached=()
for _ in $(seq "$runs"); do
  bazel_cold
  timed bazel_build "${cache_flags[@]}"
  if [[ -n $remote_cache ]]; then
    assert_all_remote_cached
  fi
  cached+=("$ms")
done
bazel shutdown
cached_ms=$(median_ms "${cached[@]}")

echo "$n libraries, $runs runs, $bazel_version, .NET SDK $sdk_version, $(uname -sm), $(nproc) cores"
echo
echo "| Build | dotnet build | Bazel |"
echo "| --- | --- | --- |"
echo "| Cold | $(fmt_s "${results[dotnet.cold]}") | $(fmt_s "${results[bazel.cold]}") |"
echo "| Warm, nothing changed | $(fmt_s "${results[dotnet.noop]}") | $(fmt_s "${results[bazel.noop]}") |"
echo "| Warm, method body edited in lib1 | $(fmt_s "${results[dotnet.body]}") | $(fmt_s "${results[bazel.body]}") |"
echo "| Warm, public signature added in lib1 | $(fmt_s "${results[dotnet.sig]}") | $(fmt_s "${results[bazel.sig]}") |"
echo "| $cache_label | | $(fmt_s "$cached_ms") |"

if [[ -n $max_ratio ]]; then
  ratio=$(awk -v b="$cached_ms" -v d="${results[dotnet.cold]}" 'BEGIN { printf "%.2f", b / d }')
  echo
  echo "$cache_label / dotnet build cold: ${ratio}x (target <= ${max_ratio}x)"
  if ! awk -v b="$cached_ms" -v d="${results[dotnet.cold]}" -v t="$max_ratio" 'BEGIN { exit !(b / d <= t) }'; then
    echo "benchmark regression: ${ratio}x exceeds target ${max_ratio}x" >&2
    exit 1
  fi
fi
