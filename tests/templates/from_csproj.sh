#!/usr/bin/env bash
# Projects from dotnet new console, classlib, mstest and xunit must build and test with the BUILD files
# sync --from-csproj writes for them, with no edit, and sync must then write their IDE projects.
# Usage: tests/templates/from_csproj.sh [scratch dir]. Runs on Linux, macOS and Windows (Git Bash).
set -euo pipefail

# Git Bash on Windows would rewrite //labels as paths.
export MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL="*"
export DOTNET_NOLOGO=1 DOTNET_CLI_TELEMETRY_OPTOUT=1 DOTNET_SKIP_FIRST_TIME_EXPERIENCE=1

# pwd -W gives Git Bash a C:/ path that Bazel and MSBuild read.
root=$(cd "$(dirname "$0")/../.." && { pwd -W 2>/dev/null || pwd; })
work=${1:-$(mktemp -d)}
mkdir -p "$work"
cd "$work"
echo "Scratch workspace: $(pwd)"

# The templates of the toolchain's default SDK, for its default target framework.
framework=net10.0

cp "$root/.bazelversion" .
cat > MODULE.bazel <<MODULE
bazel_dep(name = "rules_csharp", version = "0.0.0")
local_path_override(
    module_name = "rules_csharp",
    path = "$root",
)

csharp = use_extension("@rules_csharp//csharp:extensions.bzl", "csharp")
use_repo(csharp, "dotnet_toolchains")

register_toolchains("@dotnet_toolchains//:all")
MODULE
printf 'bazel-*\nbin/\nobj/\nMODULE.bazel.lock\n' > .gitignore

# This workspace has no lockfile to check, so Bazel writes it, and the sync runs below find it current.
lock=--lockfile_mode=update
dotnet() { bazel run "$lock" @rules_csharp//csharp:dotnet -- "$@"; }

dotnet new console -o App --framework "$framework" --no-restore
dotnet new classlib -o Lib --framework "$framework" --no-restore
dotnet new mstest -o Lib.MSTest --framework "$framework" --no-restore
dotnet new xunit -o Lib.Xunit --framework "$framework" --no-restore
dotnet add App/App.csproj reference Lib/Lib.csproj
dotnet add Lib.MSTest/Lib.MSTest.csproj reference Lib/Lib.csproj
dotnet add Lib.Xunit/Lib.Xunit.csproj reference Lib/Lib.csproj

bazel run "$lock" @rules_csharp//csharp:sync -- --from-csproj | tr -d '\r' | tee from_csproj.log
for project in App Lib Lib.MSTest Lib.Xunit; do
  test -f "$project/BUILD.bazel"
done
touch BUILD.bazel
# The lines sync printed for MODULE.bazel, as a user would paste them.
grep -E '^(nuget = use_extension|nuget\.from_lock|use_repo\(nuget)' from_csproj.log > nuget.txt
test "$(wc -l < nuget.txt)" -eq 3
{ echo; cat nuget.txt; } >> MODULE.bazel

# Everything from here on must leave the templates and the BUILD files as they are.
git init -q
git -c core.autocrlf=false add -A
git -c user.name=ci -c user.email=ci@localhost -c core.autocrlf=false commit -qm generated

# Both test projects must be tests, not libraries that bazel test would only build.
test "$(bazel query "$lock" 'kind(csharp_test, //...)' | tr -d '\r' | sort | tr '\n' ' ')" = "//Lib.MSTest:Lib.MSTest //Lib.Xunit:Lib.Xunit "
bazel test "$lock" //...
test "$(bazel run "$lock" //App | tr -d '\r')" = "Hello, World!"

bazel run "$lock" @rules_csharp//csharp:sync
for project in App Lib Lib.MSTest Lib.Xunit; do
  test -f "$project/$project.bazel.csproj"
done
bazel run "$lock" @rules_csharp//csharp:sync -- --check
git -c core.autocrlf=false diff --exit-code
echo "Templates build and test as generated."
