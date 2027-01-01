#!/usr/bin/env bash
# Builds pinned open-source repositories with dotnet build and, through the BUILD files that
# sync --from-csproj writes, with Bazel. Writes the pass rates as Markdown.
# Usage: tests/conformance/corpus.sh [work dir] [table file]
# The table also goes to $GITHUB_STEP_SUMMARY when that is set. Linux, or macOS with GNU coreutils for timeout.
set -euo pipefail
export PYTHONDONTWRITEBYTECODE=1

. "$(dirname "$0")/common.sh"
work=${1:-$(mktemp -d)}
table=${2:-$work/conformance.md}
mkdir -p "$work"
work=$(cd "$work" && pwd)
set_flags
export GIT_TERMINAL_PROMPT=0
py=(python3 "$here/corpus.py")
rm -f "$work/order.json"

# GitHub repository, pinned commit, excluded projects.
corpus=(
  "realworld-apps/aspnetcore-realworld-example-app dc4c19f5c55f7f75520033c1b55574fc28532cff -"
  "dotnet/eShop f75cb1d7f56b6a65dbe0eb578a3e8317a542d6bd src/ClientApp/ClientApp.csproj,src/HybridApp/HybridApp.csproj,tests/ClientApp.UnitTests/ClientApp.UnitTests.csproj"
  "YAFNET/YAFNET ddc6bf9d77d833aeaa363814c5ad7ec05cc9e721 -"
  "riok/mapperly 75b3c8555db112c061e848547ca3c6837b3fb25b -"
  "Cysharp/MagicOnion 1376fe321cdd54d376301ee169e10da023d27c3a -"
)

for entry in "${corpus[@]}"; do
  read -r repo sha excluded <<< "$entry"
  name=${repo/\//_}
  ws=$work/$name
  logs=$work/$name-logs
  cd "$work"
  rm -rf "$ws" "$logs"
  mkdir -p "$ws" "$logs"
  "${py[@]}" init "$work" "$logs" "$repo" "$sha"
  echo "== $repo $sha"

  if limit 180 git init --quiet "$ws" > "$logs/fetch.log" 2>&1 &&
     limit 180 git -C "$ws" fetch --quiet --depth=1 "https://github.com/$repo.git" "$sha" >> "$logs/fetch.log" 2>&1 &&
     limit 120 git -C "$ws" checkout --quiet --detach FETCH_HEAD >> "$logs/fetch.log" 2>&1 &&
     [ "$(git -C "$ws" rev-parse HEAD)" = "$sha" ]; then
    write_module
    # Several repositories target or require .NET 11. Both builds use the same SDK.
    "${py[@]}" module "$ws" 11.0.101
    cd "$ws"
    build_tools
    # Some projects run dotnet themselves in MSBuild targets, such as OpenAPI document generation.
    mkdir -p "$logs/bin"
    printf '#!/bin/sh\nexec %q "$@"\n' "$dotnet" > "$logs/bin/dotnet"
    chmod +x "$logs/bin/dotnet"
    PATH="$logs/bin:$PATH"
    "${py[@]}" discover "$ws" "$logs" "$excluded"

    if [ -f global.json ] && ! limit 60 "$dotnet" --version > /dev/null 2>&1; then
      if "${py[@]}" sdk "$ws" 2>> "$logs/sdk.log"; then
        "${py[@]}" note "$logs" "global.json allows the toolchain's SDK with rollForward latestMajor"
      else
        "${py[@]}" note "$logs" "could not relax global.json"
      fi
    fi

    if ! limit 600 "$sync" --from-csproj > sync.log 2>&1; then
      "${py[@]}" note "$logs" "sync --from-csproj failed"
    fi
    add_nuget
    if [ ! -f BUILD.bazel ] && [ ! -f BUILD ]; then touch BUILD.bazel; fi

    limit 1200 bazel build "${flags[@]}" --keep_going "--build_event_json_file=$logs/bep.json" //... > "$logs/bazel.log" 2>&1 || true

    built=()
    while IFS= read -r target; do built+=("$target"); done < <("${py[@]}" built "$ws" "$logs")
    : > "$logs/aquery.txt"
    if [ ${#built[@]} -gt 0 ]; then
      query="mnemonic(CSharpCompile, set(${built[*]}))"
      limit 300 bazel aquery "${flags[@]}" --keep_going "$query" > "$logs/aquery.txt" 2> "$logs/aquery.err" || true
    fi

    execroot=$(limit 120 bazel info "${flags[@]}" execution_root 2> /dev/null || true)
    "${py[@]}" compare "$ws" "$logs" "$dotnet" "$execroot"

    mv tools.log sync.log "$logs/"
    if [ -f nuget.txt ]; then mv nuget.txt "$logs/"; fi
    limit 60 "$dotnet" build-server shutdown > /dev/null 2>&1 || true
    limit 60 bazel shutdown 2> /dev/null || true
    PATH="${PATH#*:}"
  else
    "${py[@]}" note "$logs" "could not fetch the pinned commit"
  fi
  cd "$work"
  "${py[@]}" report "$work" "$table"
done

cat "$table"
if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
  cat "$table" >> "$GITHUB_STEP_SUMMARY"
fi
