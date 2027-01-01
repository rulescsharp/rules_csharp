#!/usr/bin/env bash
# Builds dotnet new templates from the toolchain's SDK with dotnet build and, through the BUILD files
# that sync --from-csproj writes, with Bazel. Compares the csc command line of each dotnet build with
# the CSharpCompile action of bazel aquery, and writes a pass-rate table as Markdown.
# Usage: tests/conformance/templates.sh [work dir] [table file]
# The table also goes to $GITHUB_STEP_SUMMARY when that is set. Linux, or macOS with GNU coreutils for timeout.
set -euo pipefail

. "$(dirname "$0")/common.sh"
work=${1:-$(mktemp -d)}
table=${2:-$work/conformance.md}
mkdir -p "$work"
work=$(cd "$work" && pwd)

set_flags

# template:project name. The project name differs from the template name because a project named
# xunit, nunit or mstest references the package of the same name, and restore fails with NU1108.
templates=(
  console:ConsoleApp
  classlib:ClassLib
  web:WebEmpty
  webapi:WebApi
  worker:WorkerService
  grpc:GrpcService
  webapp:RazorPagesApp
  blazor:BlazorApp
  blazorwasm:BlazorWasmApp
  xunit:XunitTests
  nunit:NunitTests
  mstest:MSTestTests
  mvc:MvcApp
  razorclasslib:RazorLib
  webapiaot:WebApiAot
)

rows=()
diffs=()
n=0 built=0 matched=0 dotnet_ok=0
sdk=""

for entry in "${templates[@]}"; do
  t=${entry%%:*}
  name=${entry#*:}
  ws=$work/$t
  rm -rf "$ws"
  mkdir -p "$ws"
  write_module
  cd "$ws"
  n=$((n + 1))
  echo "== $t"
  build_tools
  if [ -z "$sdk" ]; then
    sdk=$(limit 60 "$dotnet" --version)
  fi

  dn=no bz=no same=no note=""
  if limit 120 "$dotnet" new "$t" -n "$name" -o . --no-restore > new.log 2>&1; then
    if limit 600 "$dotnet" build --no-incremental -v:diag > diag.log 2>&1; then
      dn=yes
      dotnet_ok=$((dotnet_ok + 1))
    else
      err=$(grep -o 'error [A-Z]*[0-9]*[^[]*' diag.log | head -1 | cut -c1-80)
      note="dotnet build failed: ${err:-$(tail -n1 diag.log | cut -c1-80)}"
    fi
  else
    note="dotnet new failed"
  fi

  if limit 300 "$sync" --from-csproj > sync.log 2>&1 && [ -f BUILD.bazel ]; then
    add_nuget
    touch BUILD.bazel
    if limit 600 bazel build "${flags[@]}" //... > bazel.log 2>&1; then
      bz=yes
      built=$((built + 1))
    else
      err=$(grep -m1 -E '^[^ ]*\([0-9]+,[0-9]+\): error |Error in fail' bazel.log | sed 's/^ *//' | cut -c1-200)
      note="${note:+$note. }Bazel build failed: ${err:-$(tail -n1 bazel.log | cut -c1-200)}"
    fi
    limit 120 bazel aquery "${flags[@]}" 'mnemonic(CSharpCompile, //...)' > aquery.txt 2> aquery.err || true
    execroot=$(limit 120 bazel info "${flags[@]}" execution_root 2> /dev/null || true)
  else
    note="${note:+$note. }sync --from-csproj wrote no BUILD.bazel"
    : > aquery.txt
  fi

  if [ "$dn" = yes ] && [ "$bz" = yes ]; then
    result=$(python3 "$here/compare.py" diag.log aquery.txt diff.txt "$execroot")
    if [ "$result" = match ]; then
      same=yes
      matched=$((matched + 1))
    fi
    if [ -s diff.txt ]; then
      diffs+=("### $t"$'\n\n```\n'"$(cat diff.txt)"$'\n```')
    fi
  else
    echo "not compared" > diff.txt
  fi
  limit 60 "$dotnet" build-server shutdown > /dev/null 2>&1 || true
  limit 60 bazel shutdown 2> /dev/null || true
  rows+=("| $t | $dn | $bz | $same | ${note:-} |")
  echo "dotnet build: $dn, bazel build: $bz, compiler inputs match: $same"
done

pct() { echo $(( ($1 * 100 + n / 2) / n ))%; }
{
  echo "# dotnet build conformance"
  echo
  echo "Templates from \`dotnet new\` with the toolchain's .NET SDK $sdk, $(uname -s) $(uname -m), $(date -u +%Y-%m-%d)."
  echo "Each project gets the BUILD files that \`sync --from-csproj\` writes, with no edits."
  echo "Compiler inputs match when the normalized csc command line of \`dotnet build\` equals the CSharpCompile action from \`bazel aquery\`."
  echo "That is the strictest check, and the differences listed below are the gaps left to close."
  echo
  echo "| Template | dotnet build | Bazel build, no hand edits | Compiler inputs match | Notes |"
  echo "| --- | --- | --- | --- | --- |"
  printf '%s\n' "${rows[@]}"
  echo
  echo "| Check | Passed | Rate |"
  echo "| --- | --- | --- |"
  echo "| dotnet build | $dotnet_ok of $n | $(pct $dotnet_ok) |"
  echo "| Bazel build, no hand edits | $built of $n | $(pct $built) |"
  echo "| Compiler inputs match | $matched of $n | $(pct $matched) |"
  if [ ${#diffs[@]} -gt 0 ]; then
    echo
    echo "## Compiler input differences"
    for d in "${diffs[@]}"; do
      echo
      echo "$d"
    done
  fi
} > "$table"

cat "$table"
if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
  cat "$table" >> "$GITHUB_STEP_SUMMARY"
fi
