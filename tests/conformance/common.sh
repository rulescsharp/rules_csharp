# Shared setup for templates.sh and corpus.sh.
export MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL="*"
export DOTNET_NOLOGO=1 DOTNET_CLI_TELEMETRY_OPTOUT=1 DOTNET_SKIP_FIRST_TIME_EXPERIENCE=1
# No MSBuild nodes or build servers outlive a build, so nothing is left holding the job open.
export MSBUILDDISABLENODEREUSE=1 DOTNET_CLI_USE_MSBUILD_SERVER=0

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
root=$(cd "$here/../.." && pwd)

# No convenience symlinks, because the SDK 10 MSBuild globs walk the bazel-* links and hang.
# One disk cache for every template, so the toolchain's dotnet and sync are built once.
set_flags() {
  flags=(--symlink_prefix=/ --lockfile_mode=update "--disk_cache=$work/.disk_cache")
}

# Every step gets a time limit, so a hung build is a failed row rather than a stuck job.
limit() {
  local s=0
  timeout --kill-after=30 "$@" || s=$?
  if [ "$s" -eq 124 ] || [ "$s" -eq 137 ]; then echo "Timed out after $1 s."; fi
  return "$s"
}

write_module() {
  set_flags
  cp "$root/.bazelversion" "$ws/"
  cat > "$ws/MODULE.bazel" <<MODULE
bazel_dep(name = "rules_csharp", version = "0.0.0")
local_path_override(
    module_name = "rules_csharp",
    path = "$root",
)

csharp = use_extension("@rules_csharp//csharp:extensions.bzl", "csharp")
use_repo(csharp, "dotnet_toolchains")

register_toolchains("@dotnet_toolchains//:all")
MODULE
}

build_tools() {
  limit 900 bazel build "${flags[@]}" @rules_csharp//csharp:dotnet @rules_csharp//csharp:sync > tools.log 2>&1 ||
    { cat tools.log; echo "Cannot build the toolchain's dotnet and sync." >&2; exit 1; }
  ob=$(limit 120 bazel info "${flags[@]}" output_base 2>/dev/null)
  bindir=$ob/execroot/_main/bazel-out/*/bin/external/*rules_csharp*/csharp
  dotnet=$(ls -d $bindir/dotnet | head -1)
  sync=$(ls -d $bindir/sync | head -1)
}

add_nuget() {
  grep -E '^(nuget = use_extension|nuget\.from_lock|use_repo\(nuget|bazel_dep\(name = "(rules_csharp_proto|protobuf)")' sync.log | tr -d '\r' > nuget.txt || true
  if [ -s nuget.txt ]; then { echo; cat nuget.txt; } >> MODULE.bazel; fi
  if grep -q '^bazel_dep(name = "rules_csharp_proto"' nuget.txt; then
    # Build against the proto module of this checkout, with the prebuilt protoc its own builds use.
    cat >> MODULE.bazel <<MODULE

local_path_override(
    module_name = "rules_csharp_proto",
    path = "$root/proto",
)
MODULE
    flags+=(--@protobuf//bazel/toolchains:prefer_prebuilt_protoc)
  fi
}
