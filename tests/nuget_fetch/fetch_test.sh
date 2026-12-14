#!/usr/bin/env bash
# Fetches a signed nuget.org package through nuget.from_lock the way a user
# would, outside the rules_csharp workspace.
#
# Usage: fetch_test.sh <grpc address of a remote asset API server>
#
# 1. A fresh fetch through --experimental_remote_downloader passes.
# 2. A new output base with the same repository cache fetches with
#    --repository_disable_download.
#    On Bazel 8.5 and later it still does after packages.lock.json changes,
#    and a wrong pin in MODULE.bazel.lock is replaced by an online fetch. A
#    package added later comes from a local feed.
#    A package moved to a local feed that serves another file with the same
#    contentHash still fetches on a clean machine with --lockfile_mode=error.
# 3. A local feed with one flipped byte in the package fails and names it.
# 4. With use_public_sources = False, a feed without the package fails
#    instead of falling back to nuget.org, and a feed with it passes.
# 5. With use_public_sources = False, a lock with the Project entry a
#    ProjectReference writes fetches its packages and makes no repository for
#    the project.
# 6. Two locks of one module that pin different versions of a package in one
#    hub fail and name the package, both versions and both locks. One lock that
#    pins different versions per framework is not a conflict.
# 7. With use_public_sources = False, an empty contentHash fails, also when
#    a later tag leaves use_public_sources at its default.
# 8. A nuget_config with <clear /> and nuget.org's v3 index.json fetches from
#    nuget.org.
# 9. A nuget_config with <clear /> and another feed's v3 index.json fetches
#    from the PackageBaseAddress that index.json lists. Its <add> shares a
#    line with <clear /> and spans two lines, and a commented-out <add> for a
#    missing feed is skipped. On Bazel 8.5 and later it still fetches with
#    downloads disabled after packages.lock.json changes.
# 10. With use_public_sources = False, an SDK patch version pinned only in
#    sdk_checksums, coverlet.console and the vstest package come from a file
#    mirror, and an empty mirror fails instead of falling back to Microsoft's
#    CDN, also when a later tag leaves use_public_sources at its default.
# 11. A feed whose index.json is not a v3 service index fails and names it.
# 12. The targeting and apphost packs come from a mirror that needs the
#    toolchain tag's netrc, with its auth_patterns.
# 13. A nuget_config with a <packageSourceMapping> fetches each package only
#    from the sources its best pattern names, and a package that no pattern
#    matches fails and names the package and the patterns.
# 14. With the 8.0 and 10.0 SDKs configured, analyzing a net8.0 library
#    fetches only the 10.0 SDK.
# 15. A feed given as a plain folder path fetches, and so does a NuGet.Config
#    <add> with a relative folder, which resolves against the config's folder
#    and holds the package flat. A relative path in feeds fails and says so.
# 16. A dependency module's tags in the root's hub only add packages. They
#    don't replace the root's local_package_dirs or feeds, and don't turn
#    nuget.org off for a root that sets no sources. A hub only the dependency
#    uses still fetches from the dependency's sources.
#
# Output bases and feeds sit under a path with a space and a %.
set -euo pipefail

if [[ $# -ne 1 ]]; then
  echo "usage: $0 <remote downloader grpc address>" >&2
  exit 2
fi
REMOTE="$1"
RULES_CSHARP="$(cd "$(dirname "$0")/../.." && pwd)"
WORK="$(mktemp -d)/fetch 100% test"
mkdir -p "$WORK"
OUTPUT_BASES=()

cleanup() {
  for ob in "${OUTPUT_BASES[@]}"; do
    bazel --output_base="$ob" shutdown >/dev/null 2>&1 || true
  done
  chmod -R u+w "$WORK" 2>/dev/null || true
  rm -rf "$(dirname "$WORK")"
}
trap cleanup EXIT

# PolySharp 1.14.1 is repository signed on nuget.org. The contentHash is the
# one dotnet restore writes, which covers the package without its signature.
PACKAGE_ID=PolySharp
PACKAGE_VERSION=1.14.1
CONTENT_HASH="mOOmFYwad3MIOL14VCjj02LljyF1GNw1wP0YVlxtcPvqdxjGGMNdNJJxHptlry3MOd8b40Flm8RPOM8JOlN2sQ=="

write_module() {
  local dir="$1" from_lock="$2" content_hash="${3-$CONTENT_HASH}"
  mkdir -p "$dir"
  cat >"$dir/MODULE.bazel" <<MODULE
bazel_dep(name = "rules_csharp")
local_path_override(
    module_name = "rules_csharp",
    path = "$RULES_CSHARP",
)

nuget = use_extension("@rules_csharp//csharp:extensions.bzl", "nuget")
nuget.from_lock(
    $from_lock
)
use_repo(nuget, "nuget_polysharp")
MODULE
  touch "$dir/BUILD.bazel"
  cat >"$dir/packages.lock.json" <<LOCK
{
  "version": 2,
  "dependencies": {
    "net8.0": {
      "$PACKAGE_ID": {
        "type": "Direct",
        "requested": "[$PACKAGE_VERSION, )",
        "resolved": "$PACKAGE_VERSION",
        "contentHash": "$content_hash"
      }
    }
  }
}
LOCK
}

# Runs bazel query on the package in a module with its own output base.
fetch() {
  local dir="$1" ob="$2"
  shift 2
  OUTPUT_BASES+=("$ob")
  (cd "$dir" && bazel --output_base="$ob" query "$@" @nuget_polysharp//:PolySharp)
}

REPO_CACHE="$WORK/repository cache"

echo "--- fresh fetch through the remote downloader"
write_module "$WORK/module" 'packages_lock_json = "//:packages.lock.json",'
fetch "$WORK/module" "$WORK/output base 1" \
  --repository_cache="$REPO_CACHE" \
  --experimental_remote_downloader="$REMOTE" \
  --remote_cache="$REMOTE"

echo "--- new output base, same repository cache, downloads disabled"
fetch "$WORK/module" "$WORK/output base 2" \
  --repository_cache="$REPO_CACHE" \
  --repository_disable_download

# Bazel 8.5 added module_ctx facts, which keep each package's pin when the
# extension runs again.
if [[ "$(bazel --version)" =~ ^bazel\ ([0-9]+)\.([0-9]+) ]] &&
  (( BASH_REMATCH[1] > 8 || (BASH_REMATCH[1] == 8 && BASH_REMATCH[2] >= 5) )); then
  echo "--- edited packages.lock.json, same repository cache, downloads disabled"
  sed -i 's/"requested": "\[/"requested": "[ /' "$WORK/module/packages.lock.json"
  fetch "$WORK/module" "$WORK/output base 2b" \
    --repository_cache="$REPO_CACHE" \
    --repository_disable_download

  echo "--- stale pin in MODULE.bazel.lock, edited packages.lock.json"
  ZEROS="$(printf '0%.0s' {1..64})"
  sed -i -E "s#(\"polysharp/$PACKAGE_VERSION/[^\"]*\": \")[0-9a-f]{64}#\1$ZEROS#" "$WORK/module/MODULE.bazel.lock"
  grep -q "$ZEROS" "$WORK/module/MODULE.bazel.lock"
  sed -i 's/"requested": "\[ /"requested": "[/' "$WORK/module/packages.lock.json"
  fetch "$WORK/module" "$WORK/output base 2c" --repository_cache="$REPO_CACHE"
  if grep -q "$ZEROS" "$WORK/module/MODULE.bazel.lock"; then
    echo "FAIL: the stale pin stayed in MODULE.bazel.lock" >&2
    exit 1
  fi

  echo "--- new package from a local feed only, edited packages.lock.json"
  NEW_FEED="$WORK/new feed"
  mkdir -p "$NEW_FEED"
  python3 -c 'import sys, zipfile; zipfile.ZipFile(sys.argv[1], "w").writestr("Tiny.nuspec", "<package/>")' \
    "$NEW_FEED/Tiny.1.0.0.nupkg"
  TINY_HASH="$(openssl dgst -sha512 -binary "$NEW_FEED/Tiny.1.0.0.nupkg" | base64 -w0)"
  sed -i "s#^    \"net8.0\": {#&\n      \"Tiny\": {\"type\": \"Direct\", \"requested\": \"[1.0.0, )\", \"resolved\": \"1.0.0\", \"contentHash\": \"$TINY_HASH\"},#" \
    "$WORK/module/packages.lock.json"
  grep -q '"Tiny"' "$WORK/module/packages.lock.json"
  sed -i "s#^    packages_lock_json = \"//:packages.lock.json\",#&\n    local_package_dirs = [\"$NEW_FEED\"],#" \
    "$WORK/module/MODULE.bazel"
  grep -q "local_package_dirs" "$WORK/module/MODULE.bazel"
  fetch "$WORK/module" "$WORK/output base 2d" --repository_cache="$REPO_CACHE"
  FACTS=1
fi

echo "--- package moved to a feed that serves it signed differently, then a clean machine"
SIGNED="$WORK/signed feed"
UNSIGNED="$WORK/unsigned feed"
mkdir -p "$SIGNED" "$UNSIGNED"
python3 - "$UNSIGNED/Tiny.1.0.0.nupkg" "$SIGNED/Tiny.1.0.0.nupkg" <<'PY'
import shutil, sys, zipfile
unsigned, signed = sys.argv[1:]
date = (2020, 1, 1, 0, 0, 0)
with zipfile.ZipFile(unsigned, "w") as z:
    z.writestr(zipfile.ZipInfo("Tiny.nuspec", date), "<package/>")
shutil.copy(unsigned, signed)
with zipfile.ZipFile(signed, "a") as z:
    z.writestr(zipfile.ZipInfo(".signature.p7s", date), "signature")
PY
TINY_HASH="$(openssl dgst -sha512 -binary "$UNSIGNED/Tiny.1.0.0.nupkg" | base64 -w0)"
mkdir -p "$WORK/moved"
touch "$WORK/moved/BUILD.bazel"
cat >"$WORK/moved/MODULE.bazel" <<MODULE
bazel_dep(name = "rules_csharp")
local_path_override(
    module_name = "rules_csharp",
    path = "$RULES_CSHARP",
)

nuget = use_extension("@rules_csharp//csharp:extensions.bzl", "nuget")
nuget.from_lock(
    packages_lock_json = "//:packages.lock.json",
    local_package_dirs = ["$SIGNED"],
    use_public_sources = False,
)
use_repo(nuget, "nuget_tiny")
MODULE
cat >"$WORK/moved/packages.lock.json" <<LOCK
{
  "version": 2,
  "dependencies": {
    "net8.0": {
      "Tiny": {"type": "Direct", "requested": "[1.0.0, )", "resolved": "1.0.0", "contentHash": "$TINY_HASH"}
    }
  }
}
LOCK
fetch_tiny() {
  local ob="$1"
  shift
  OUTPUT_BASES+=("$ob")
  (cd "$WORK/moved" && bazel --output_base="$ob" query "$@" @nuget_tiny//:Tiny)
}
fetch_tiny "$WORK/output base 2e" --repository_cache="$WORK/repository cache 2e"
sed -i "s#$SIGNED#$UNSIGNED#" "$WORK/moved/MODULE.bazel"
grep -q "$UNSIGNED" "$WORK/moved/MODULE.bazel"
fetch_tiny "$WORK/output base 2e" --repository_cache="$WORK/repository cache 2e"
fetch_tiny "$WORK/output base 2f" --repository_cache="$WORK/repository cache 2f" --lockfile_mode=error

echo "--- tampered package in a local feed"
FEED="$WORK/local feed"
mkdir -p "$FEED"
NUPKG="$FEED/$PACKAGE_ID.$PACKAGE_VERSION.nupkg"
curl -fsSL -o "$NUPKG" \
  "https://api.nuget.org/v3-flatcontainer/polysharp/$PACKAGE_VERSION/polysharp.$PACKAGE_VERSION.nupkg"
# Offset 100 is inside the compressed _rels/.rels, the first entry, which the
# contentHash covers.
byte=$(od -An -tu1 -j100 -N1 "$NUPKG" | tr -d ' ')
printf "$(printf '\\%03o' $((byte ^ 1)))" | dd of="$NUPKG" bs=1 seek=100 conv=notrunc 2>/dev/null
write_module "$WORK/tampered" "packages_lock_json = \"//:packages.lock.json\",
    local_package_dirs = [\"$FEED\"],"
if fetch "$WORK/tampered" "$WORK/output base 3" \
  --repository_cache="$REPO_CACHE" >"$WORK/tampered.log" 2>&1; then
  cat "$WORK/tampered.log"
  echo "FAIL: the tampered package fetched" >&2
  exit 1
fi
if ! grep -q "$PACKAGE_ID $PACKAGE_VERSION: the downloaded package does not match its contentHash" "$WORK/tampered.log"; then
  cat "$WORK/tampered.log"
  echo "FAIL: the tampered fetch failed without naming the package" >&2
  exit 1
fi

echo "--- public sources off, feed without the package"
EMPTY_FEED="$WORK/empty feed"
mkdir -p "$EMPTY_FEED"
write_module "$WORK/private missing" "packages_lock_json = \"//:packages.lock.json\",
    local_package_dirs = [\"$EMPTY_FEED\"],
    use_public_sources = False,"
if fetch "$WORK/private missing" "$WORK/output base 4" >"$WORK/private_missing.log" 2>&1; then
  cat "$WORK/private_missing.log"
  echo "FAIL: the package fetched from a public source" >&2
  exit 1
fi
if grep -q "api.nuget.org" "$WORK/private_missing.log"; then
  cat "$WORK/private_missing.log"
  echo "FAIL: the fetch tried nuget.org" >&2
  exit 1
fi

echo "--- public sources off, feed with the package"
PRIVATE_FEED="$WORK/private feed"
mkdir -p "$PRIVATE_FEED"
curl -fsSL -o "$PRIVATE_FEED/$PACKAGE_ID.$PACKAGE_VERSION.nupkg" \
  "https://api.nuget.org/v3-flatcontainer/polysharp/$PACKAGE_VERSION/polysharp.$PACKAGE_VERSION.nupkg"
write_module "$WORK/private" "packages_lock_json = \"//:packages.lock.json\",
    local_package_dirs = [\"$PRIVATE_FEED\"],
    use_public_sources = False,"
fetch "$WORK/private" "$WORK/output base 5"

echo "--- public sources off, lock with a ProjectReference"
write_module "$WORK/project ref" "packages_lock_json = \"//:packages.lock.json\",
    local_package_dirs = [\"$PRIVATE_FEED\"],
    use_public_sources = False,"
# The shape dotnet restore writes for App.csproj with a ProjectReference to
# Lib.csproj, which uses the package.
cat >"$WORK/project ref/packages.lock.json" <<LOCK
{
  "version": 2,
  "dependencies": {
    "net8.0": {
      "$PACKAGE_ID": {
        "type": "Transitive",
        "resolved": "$PACKAGE_VERSION",
        "contentHash": "$CONTENT_HASH"
      },
      "lib": {
        "type": "Project",
        "dependencies": {
          "$PACKAGE_ID": "[$PACKAGE_VERSION, )"
        }
      }
    }
  }
}
LOCK
echo 'use_repo(nuget, "nuget")' >>"$WORK/project ref/MODULE.bazel"
OUTPUT_BASES+=("$WORK/output base 14")
if ! (cd "$WORK/project ref" && bazel --output_base="$WORK/output base 14" query @nuget//:all) >"$WORK/project_ref.log" 2>&1; then
  cat "$WORK/project_ref.log"
  echo "FAIL: a lock with a Project entry did not fetch" >&2
  exit 1
fi
if ! grep -qx "@nuget//:$PACKAGE_ID" "$WORK/project_ref.log" || grep -qx "@nuget//:lib" "$WORK/project_ref.log"; then
  cat "$WORK/project_ref.log"
  echo "FAIL: the hub should hold the package and not the project" >&2
  exit 1
fi

echo "--- two locks in one hub pin different versions"
write_module "$WORK/conflict" "packages_lock_json = \"//:packages.lock.json\",
    local_package_dirs = [\"$PRIVATE_FEED\"],
    use_public_sources = False,
)
nuget.from_lock(
    packages_lock_json = \"//other:packages.lock.json\","
mkdir -p "$WORK/conflict/other"
touch "$WORK/conflict/other/BUILD.bazel"
sed 's/"resolved": "[^"]*"/"resolved": "1.0.0"/' "$WORK/conflict/packages.lock.json" >"$WORK/conflict/other/packages.lock.json"
if fetch "$WORK/conflict" "$WORK/output base 15" >"$WORK/conflict.log" 2>&1; then
  cat "$WORK/conflict.log"
  echo "FAIL: locks with different versions of one package fetched" >&2
  exit 1
fi
if ! grep -q "$PACKAGE_ID is locked at 1.0.0 in .*//other:packages.lock.json but at $PACKAGE_VERSION in .*//:packages.lock.json" "$WORK/conflict.log"; then
  cat "$WORK/conflict.log"
  echo "FAIL: the conflict error did not name the package, versions and locks" >&2
  exit 1
fi

echo "--- one lock pins different versions per framework"
write_module "$WORK/multi target" "packages_lock_json = \"//:packages.lock.json\",
    local_package_dirs = [\"$PRIVATE_FEED\"],
    use_public_sources = False,"
python3 - "$WORK/multi target/packages.lock.json" <<'PY'
import json, sys
path = sys.argv[1]
lock = json.load(open(path))
net8 = lock["dependencies"]["net8.0"]
lock["dependencies"]["net10.0"] = {k: dict(v, resolved="1.0.0") for k, v in net8.items()}
json.dump(lock, open(path, "w"))
PY
fetch "$WORK/multi target" "$WORK/output base 16" >"$WORK/multi_target.log" 2>&1 || true
if grep -q "is locked at" "$WORK/multi_target.log"; then
  cat "$WORK/multi_target.log"
  echo "FAIL: one lock with per-framework versions reported a conflict" >&2
  exit 1
fi

echo "--- public sources off, empty contentHash"
write_module "$WORK/no hash" "packages_lock_json = \"//:packages.lock.json\",
    local_package_dirs = [\"$PRIVATE_FEED\"],
    use_public_sources = False," ""
if fetch "$WORK/no hash" "$WORK/output base 6" >"$WORK/no_hash.log" 2>&1; then
  cat "$WORK/no_hash.log"
  echo "FAIL: a package with an empty contentHash fetched" >&2
  exit 1
fi
if ! grep -q "$PACKAGE_ID $PACKAGE_VERSION has an empty contentHash" "$WORK/no_hash.log"; then
  cat "$WORK/no_hash.log"
  echo "FAIL: the empty contentHash fetch failed without naming the package" >&2
  exit 1
fi

echo "--- public sources off in one tag, empty contentHash in a later tag"
write_module "$WORK/two tags" "packages_lock_json = \"//:empty.lock.json\",
    local_package_dirs = [\"$PRIVATE_FEED\"],
    use_public_sources = False,"
echo '{"version": 2, "dependencies": {}}' >"$WORK/two tags/empty.lock.json"
cp "$WORK/no hash/packages.lock.json" "$WORK/two tags/no_hash.lock.json"
cat >>"$WORK/two tags/MODULE.bazel" <<MODULE
nuget.from_lock(
    packages_lock_json = "//:no_hash.lock.json",
)
MODULE
if fetch "$WORK/two tags" "$WORK/output base 9" >"$WORK/two_tags.log" 2>&1; then
  cat "$WORK/two_tags.log"
  echo "FAIL: a later tag turned public sources back on" >&2
  exit 1
fi
if ! grep -q "$PACKAGE_ID $PACKAGE_VERSION has an empty contentHash" "$WORK/two_tags.log"; then
  cat "$WORK/two_tags.log"
  echo "FAIL: the two tag fetch failed without naming the package" >&2
  exit 1
fi

echo "--- nuget_config with <clear /> and nuget.org's index.json"
write_module "$WORK/nuget config" 'packages_lock_json = "//:packages.lock.json",
    nuget_config = "//:NuGet.Config",'
cat >"$WORK/nuget config/NuGet.Config" <<CONFIG
<?xml version="1.0" encoding="utf-8"?>
<configuration>
  <packageSources>
    <clear />
    <add key="nuget.org" value="https://api.nuget.org/v3/index.json" />
  </packageSources>
</configuration>
CONFIG
fetch "$WORK/nuget config" "$WORK/output base 10"

# 8.0.404 isn't one of the SDKs rules_csharp knows, so only sdk_checksums
# pins it. The hash is the one releases.json lists for the file.
SDK_VERSION=8.0.404
SDK_ARCHIVE="dotnet-sdk-$SDK_VERSION-linux-x64.tar.gz"
SDK_SHA512=2f166f7f3bd508154d72d1783ffac6e0e3c92023ccc2c6de49d22b411fc8b9e6dd03e7576acc1bb5870a6951181129ba77f3bf94bb45fe9c70105b1b896b9bb9
REF_PACK_VERSION=8.0.11
NETCORE_REF_NUPKG="microsoft.netcore.app.ref.$REF_PACK_VERSION.nupkg"
NETCORE_REF_SHA256=968e8c027bc54350c10e1fbda9dc73389320002b2f1638f67b96e1ade278bf42
ASPNETCORE_REF_NUPKG="microsoft.aspnetcore.app.ref.$REF_PACK_VERSION.nupkg"
ASPNETCORE_REF_SHA256=757275875c72788fa5cdda0d898b662c1ce44271ca65c59292c8eea3bd32a799
SDK_MIRROR="$WORK/sdk mirror"
COVERLET=coverlet.console.10.1.0.nupkg
VSTEST=microsoft.testplatform.portable.18.12.0.nupkg

write_sdk_module() {
  local dir="$1" mirror_url="$2"
  mkdir -p "$dir"
  cat >"$dir/MODULE.bazel" <<MODULE
bazel_dep(name = "rules_csharp")
local_path_override(
    module_name = "rules_csharp",
    path = "$RULES_CSHARP",
)

csharp = use_extension("@rules_csharp//csharp:extensions.bzl", "csharp")
csharp.toolchain(
    dotnet_versions = ["$SDK_VERSION"],
    mirror_urls = ["$mirror_url"],
    sdk_checksums = {
        "$SDK_ARCHIVE": "$SDK_SHA512",
        "$NETCORE_REF_NUPKG": "$NETCORE_REF_SHA256",
        "$ASPNETCORE_REF_NUPKG": "$ASPNETCORE_REF_SHA256",
    },
    use_public_sources = False,
)
use_repo(csharp, "csharp_coverlet", "csharp_vstest", "dotnet_aspnetcore_ref_8_0_404", "dotnet_exec_8_0_404_linux_x86_64", "dotnet_ref_8_0_404")
MODULE
  touch "$dir/BUILD.bazel"
}

# file:// URL of a path, with the space and % escaped.
file_url() {
  local path="${1//%/%25}"
  echo "file://${path// /%20}"
}

echo "--- public sources off, SDK and coverlet from an empty mirror"
EMPTY_MIRROR="$WORK/empty mirror"
mkdir -p "$EMPTY_MIRROR"
write_sdk_module "$WORK/sdk missing" "$(file_url "$EMPTY_MIRROR")"
OUTPUT_BASES+=("$WORK/output base 7")
if (cd "$WORK/sdk missing" && bazel --output_base="$WORK/output base 7" query --repository_cache="$WORK/sdk repo cache" @dotnet_exec_8_0_404_linux_x86_64//:all) >"$WORK/sdk_missing.log" 2>&1; then
  cat "$WORK/sdk_missing.log"
  echo "FAIL: the SDK fetched from a public source" >&2
  exit 1
fi
if grep -qE "builds\.dotnet\.microsoft\.com|azureedge\.net" "$WORK/sdk_missing.log"; then
  cat "$WORK/sdk_missing.log"
  echo "FAIL: the SDK fetch tried Microsoft's CDN" >&2
  exit 1
fi
if (cd "$WORK/sdk missing" && bazel --output_base="$WORK/output base 7" query --repository_cache="$WORK/sdk repo cache" @dotnet_ref_8_0_404//:ref_pack) >"$WORK/ref_missing.log" 2>&1; then
  cat "$WORK/ref_missing.log"
  echo "FAIL: the ref pack fetched from a public source" >&2
  exit 1
fi
if grep -qE "nuget\.org|builds\.dotnet\.microsoft\.com|azureedge\.net" "$WORK/ref_missing.log"; then
  cat "$WORK/ref_missing.log"
  echo "FAIL: the ref pack fetch tried a public host" >&2
  exit 1
fi

echo "--- public sources off in one toolchain tag, default in a later tag"
write_sdk_module "$WORK/sdk two tags" "$(file_url "$EMPTY_MIRROR")"
cat >>"$WORK/sdk two tags/MODULE.bazel" <<MODULE
csharp.toolchain(
    dotnet_versions = ["$SDK_VERSION"],
)
MODULE
OUTPUT_BASES+=("$WORK/output base 11")
if (cd "$WORK/sdk two tags" && bazel --output_base="$WORK/output base 11" query --repository_cache="$WORK/sdk repo cache" @dotnet_exec_8_0_404_linux_x86_64//:all) >"$WORK/sdk_two_tags.log" 2>&1; then
  cat "$WORK/sdk_two_tags.log"
  echo "FAIL: a later toolchain tag turned public sources back on" >&2
  exit 1
fi
if grep -qE "builds\.dotnet\.microsoft\.com|azureedge\.net" "$WORK/sdk_two_tags.log"; then
  cat "$WORK/sdk_two_tags.log"
  echo "FAIL: the SDK fetch tried Microsoft's CDN" >&2
  exit 1
fi

echo "--- public sources off, SDK, coverlet and vstest from a mirror"
mkdir -p "$SDK_MIRROR/dotnet/Sdk/$SDK_VERSION"
curl -fsSL -o "$SDK_MIRROR/dotnet/Sdk/$SDK_VERSION/$SDK_ARCHIVE" \
  "https://builds.dotnet.microsoft.com/dotnet/Sdk/$SDK_VERSION/$SDK_ARCHIVE"
curl -fsSL -o "$SDK_MIRROR/$NETCORE_REF_NUPKG" \
  "https://api.nuget.org/v3-flatcontainer/microsoft.netcore.app.ref/$REF_PACK_VERSION/$NETCORE_REF_NUPKG"
curl -fsSL -o "$SDK_MIRROR/$ASPNETCORE_REF_NUPKG" \
  "https://api.nuget.org/v3-flatcontainer/microsoft.aspnetcore.app.ref/$REF_PACK_VERSION/$ASPNETCORE_REF_NUPKG"
curl -fsSL -o "$SDK_MIRROR/$COVERLET" \
  "https://api.nuget.org/v3-flatcontainer/coverlet.console/10.1.0/$COVERLET"
curl -fsSL -o "$SDK_MIRROR/$VSTEST" \
  "https://api.nuget.org/v3-flatcontainer/microsoft.testplatform.portable/18.12.0/$VSTEST"
write_sdk_module "$WORK/sdk" "$(file_url "$SDK_MIRROR")"
OUTPUT_BASES+=("$WORK/output base 8")
(cd "$WORK/sdk" && bazel --output_base="$WORK/output base 8" query \
  --repository_cache="$WORK/sdk repo cache" "@dotnet_exec_8_0_404_linux_x86_64//:all + @dotnet_ref_8_0_404//:ref_pack + @dotnet_aspnetcore_ref_8_0_404//:aspnetcore_ref_pack + @csharp_coverlet//:files + @csharp_vstest//:vstest_files")

echo "--- targeting and apphost packs, coverlet and vstest from a mirror behind the tag's netrc"
PACK_VERSION=10.0.15
AUTH_MIRROR="$WORK/auth mirror"
mkdir -p "$AUTH_MIRROR"
for nupkg in microsoft.netcore.app.ref microsoft.netcore.app.host.linux-x64; do
  curl -fsSL -o "$AUTH_MIRROR/$nupkg.$PACK_VERSION.nupkg" \
    "https://api.nuget.org/v3-flatcontainer/$nupkg/$PACK_VERSION/$nupkg.$PACK_VERSION.nupkg"
done
cp "$SDK_MIRROR/$COVERLET" "$SDK_MIRROR/$VSTEST" "$AUTH_MIRROR/"
# Serves the mirror only to "Bearer secret" and logs each file it serves, so a
# fetch that skips the netrc falls back to nuget.org and leaves the log empty.
python3 - "$AUTH_MIRROR" "$WORK/auth_port" "$WORK/auth_served" <<'PY' &
import http.server, os, sys
root, port_file, served = sys.argv[1:]
class H(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *a, **k):
        super().__init__(*a, directory=root, **k)
    def do_GET(self):
        if self.headers.get("Authorization") != "Bearer secret":
            self.send_error(401)
            return
        with open(served, "a") as f:
            f.write(self.path + "\n")
        super().do_GET()
s = http.server.HTTPServer(("127.0.0.1", 0), H)
open(port_file + ".tmp", "w").write(str(s.server_port))
os.rename(port_file + ".tmp", port_file)
s.serve_forever()
PY
AUTH_SERVER=$!
trap 'kill $AUTH_SERVER 2>/dev/null || true; cleanup' EXIT
for _ in $(seq 50); do [[ -f "$WORK/auth_port" ]] && break; sleep 0.1; done
mkdir -p "$WORK/auth"
cat >"$WORK/auth/MODULE.bazel" <<MODULE
bazel_dep(name = "rules_csharp")
local_path_override(
    module_name = "rules_csharp",
    path = "$RULES_CSHARP",
)

csharp = use_extension("@rules_csharp//csharp:extensions.bzl", "csharp")
csharp.toolchain(
    auth_patterns = {"127.0.0.1": "Bearer <password>"},
    dotnet_versions = ["10.0.115"],
    mirror_urls = ["http://127.0.0.1:$(cat "$WORK/auth_port")"],
    netrc = "//:custom.netrc",
)
use_repo(csharp, "csharp_coverlet", "csharp_vstest", "dotnet_apphost_10_0_115_linux_x86_64", "dotnet_ref_10_0_115")
MODULE
touch "$WORK/auth/BUILD.bazel"
echo "machine 127.0.0.1 password secret" >"$WORK/auth/custom.netrc"
OUTPUT_BASES+=("$WORK/output base 17")
(cd "$WORK/auth" && bazel --output_base="$WORK/output base 17" query \
  --repository_cache="$WORK/auth repo cache" \
  "@dotnet_ref_10_0_115//:ref_pack + @dotnet_apphost_10_0_115_linux_x86_64//:host_pack + @csharp_coverlet//:files + @csharp_vstest//:vstest_files")
for nupkg in microsoft.netcore.app.ref microsoft.netcore.app.host.linux-x64; do
  if ! grep -qx "/$nupkg.$PACK_VERSION.nupkg" "$WORK/auth_served" 2>/dev/null; then
    echo "FAIL: $nupkg did not come from the mirror with the netrc" >&2
    exit 1
  fi
done
for f in "$COVERLET" "$VSTEST"; do
  if ! grep -qx "/$f" "$WORK/auth_served"; then
    echo "FAIL: $f did not come from the mirror with the netrc" >&2
    exit 1
  fi
done

echo "--- nuget_config with <clear /> and another feed's index.json"
V3_FEED="$WORK/v3 feed"
mkdir -p "$V3_FEED/flat2/polysharp/$PACKAGE_VERSION"
cp "$PRIVATE_FEED/$PACKAGE_ID.$PACKAGE_VERSION.nupkg" \
  "$V3_FEED/flat2/polysharp/$PACKAGE_VERSION/polysharp.$PACKAGE_VERSION.nupkg"
cat >"$V3_FEED/index.json" <<INDEX
{
  "version": "3.0.0",
  "resources": [
    {"@id": "$(file_url "$V3_FEED/flat2")/", "@type": "PackageBaseAddress/3.0.0"}
  ]
}
INDEX
write_module "$WORK/v3 config" 'packages_lock_json = "//:packages.lock.json",
    nuget_config = "//:NuGet.Config",'
cat >"$WORK/v3 config/NuGet.Config" <<CONFIG
<?xml version="1.0" encoding="utf-8"?>
<configuration>
  <packageSources>
    <clear /><add key="private"
                  value="$(file_url "$V3_FEED/index.json")" />
    <!--
    <add key="old" value="$(file_url "$WORK/gone/index.json")" />
    -->
  </packageSources>
</configuration>
CONFIG
fetch "$WORK/v3 config" "$WORK/output base 12"
if [[ -n "${FACTS-}" ]]; then
  echo "--- nuget_config with a v3 index.json, edited packages.lock.json, downloads disabled"
  sed -i 's/"requested": "\[/"requested": "[ /' "$WORK/v3 config/packages.lock.json"
  fetch "$WORK/v3 config" "$WORK/output base 12b" --repository_disable_download
fi

echo "--- nuget_config with a <packageSourceMapping>"
# The tampered copy sits on the first source. The package is mapped only to
# the second, so it passes only if the first is never tried.
BAD_FEED="$WORK/bad v3 feed"
mkdir -p "$BAD_FEED/flat/polysharp/$PACKAGE_VERSION"
cp "$NUPKG" "$BAD_FEED/flat/polysharp/$PACKAGE_VERSION/polysharp.$PACKAGE_VERSION.nupkg"
cat >"$BAD_FEED/index.json" <<INDEX
{
  "version": "3.0.0",
  "resources": [
    {"@id": "$(file_url "$BAD_FEED/flat")/", "@type": "PackageBaseAddress/3.0.0"}
  ]
}
INDEX
write_mapped_config() {
  local dir="$1" patterns="$2"
  write_module "$dir" 'packages_lock_json = "//:packages.lock.json",
    nuget_config = "//:NuGet.Config",'
  cat >"$dir/NuGet.Config" <<CONFIG
<?xml version="1.0" encoding="utf-8"?>
<configuration>
  <packageSources>
    <clear />
    <add key="bad" value="$(file_url "$BAD_FEED/index.json")" />
    <add key="private" value="$(file_url "$V3_FEED/index.json")" />
  </packageSources>
  <packageSourceMapping>
    $patterns
  </packageSourceMapping>
</configuration>
CONFIG
}
write_mapped_config "$WORK/mapped config" '<packageSource key="bad"><package pattern="*" /><package pattern="Poly.*" /></packageSource>
    <packageSource key="private"><package pattern="polysharp" /></packageSource>'
fetch "$WORK/mapped config" "$WORK/output base 18"

echo "--- nuget_config with a <packageSourceMapping> that matches no pattern"
write_mapped_config "$WORK/unmapped config" '<packageSource key="private"><package pattern="Contoso.*" /></packageSource>'
if fetch "$WORK/unmapped config" "$WORK/output base 19" >"$WORK/unmapped.log" 2>&1; then
  cat "$WORK/unmapped.log"
  echo "FAIL: a package that no pattern matches fetched" >&2
  exit 1
fi
if ! grep -q "PolySharp matches no package pattern in the <packageSourceMapping> of .*Contoso" "$WORK/unmapped.log"; then
  cat "$WORK/unmapped.log"
  echo "FAIL: the error does not name the package and the patterns" >&2
  exit 1
fi

echo "--- nuget_config with an index.json that is not a service index"
echo "<html>Sign in</html>" >"$V3_FEED/index.json"
# A module of its own, because the last case's MODULE.bazel.lock already holds
# the package base, so Bazel would not read index.json again.
write_module "$WORK/not index config" 'packages_lock_json = "//:packages.lock.json",
    nuget_config = "//:NuGet.Config",'
cp "$WORK/v3 config/NuGet.Config" "$WORK/not index config/"
if fetch "$WORK/not index config" "$WORK/output base 13" >"$WORK/not_index.log" 2>&1; then
  cat "$WORK/not_index.log"
  echo "FAIL: a feed with a non-JSON index.json fetched" >&2
  exit 1
fi
if ! grep -q "index.json is not a v3 service index" "$WORK/not_index.log"; then
  cat "$WORK/not_index.log"
  echo "FAIL: the error does not name the index.json" >&2
  exit 1
fi

echo "--- plain folder feeds"
PLAIN="$WORK/plain"
mkdir -p "$PLAIN/feed/tiny/1.0.0" "$PLAIN/config/pkgs" "$PLAIN/root"
python3 -c 'import sys, zipfile; z = zipfile.ZipFile(sys.argv[1], "w"); z.writestr(zipfile.ZipInfo("Tiny.nuspec", (2020, 1, 1, 0, 0, 0)), "<package/>"); z.close()' \
  "$PLAIN/feed/tiny/1.0.0/tiny.1.0.0.nupkg"
cp "$PLAIN/feed/tiny/1.0.0/tiny.1.0.0.nupkg" "$PLAIN/config/pkgs/Tiny.1.0.0.nupkg"
PLAIN_HASH="$(openssl dgst -sha512 -binary "$PLAIN/config/pkgs/Tiny.1.0.0.nupkg" | base64 -w0)"
cat >"$PLAIN/packages.lock.json" <<LOCK
{
  "version": 2,
  "dependencies": {
    "net8.0": {
      "Tiny": {"type": "Direct", "requested": "[1.0.0, )", "resolved": "1.0.0", "contentHash": "$PLAIN_HASH"}
    }
  }
}
LOCK
write_tiny_module() {
  local dir="$1" from_lock="$2" extra="${3-}"
  mkdir -p "$dir"
  touch "$dir/BUILD.bazel"
  cat >"$dir/MODULE.bazel" <<MODULE
bazel_dep(name = "rules_csharp")
local_path_override(
    module_name = "rules_csharp",
    path = "$RULES_CSHARP",
)
$extra
nuget = use_extension("@rules_csharp//csharp:extensions.bzl", "nuget")
nuget.from_lock(
    packages_lock_json = "//:packages.lock.json",
    $from_lock
)
MODULE
  cp "$PLAIN/packages.lock.json" "$dir/"
}
fetch_plain() {
  local dir="$1" ob="$2"
  OUTPUT_BASES+=("$ob")
  (cd "$dir" && bazel --output_base="$ob" query @nuget_tiny//:Tiny)
}
write_tiny_module "$PLAIN/root" "feeds = [\"$PLAIN/feed\"],
    use_public_sources = False,"
echo 'use_repo(nuget, "nuget_tiny")' >>"$PLAIN/root/MODULE.bazel"
fetch_plain "$PLAIN/root" "$WORK/output base 19"
write_tiny_module "$PLAIN/config" 'nuget_config = "//:NuGet.Config",'
echo 'use_repo(nuget, "nuget_tiny")' >>"$PLAIN/config/MODULE.bazel"
cat >"$PLAIN/config/NuGet.Config" <<'CONFIG'
<configuration>
  <packageSources>
    <clear />
    <add key="local" value="./pkgs" />
  </packageSources>
</configuration>
CONFIG
fetch_plain "$PLAIN/config" "$WORK/output base 19"
sed -i "s#\"$PLAIN/feed\"#\"feed\"#" "$PLAIN/root/MODULE.bazel"
if fetch_plain "$PLAIN/root" "$WORK/output base 19" >"$WORK/relative_feed.log" 2>&1; then
  cat "$WORK/relative_feed.log"
  echo "FAIL: a relative path in feeds fetched" >&2
  exit 1
fi
if ! grep -q 'Feed "feed" is a relative path. Use an absolute path or a file:// URL.' "$WORK/relative_feed.log"; then
  cat "$WORK/relative_feed.log"
  echo "FAIL: the relative feed error does not say what to use" >&2
  exit 1
fi

echo "--- a dependency's tags in the root's hub only add packages"
SHARED="$WORK/shared hub"
mkdir -p "$SHARED/dep" "$SHARED/empty"
touch "$SHARED/dep/BUILD.bazel"
# The dependency points the root's hub at an empty folder and a feed that
# doesn't exist, with nuget.org off, and has a hub of its own.
cat >"$SHARED/dep/MODULE.bazel" <<MODULE
module(name = "dep_mod")

bazel_dep(name = "rules_csharp")

nuget = use_extension("@rules_csharp//csharp:extensions.bzl", "nuget")
nuget.from_lock(
    packages_lock_json = "//:packages.lock.json",
    local_package_dirs = ["$SHARED/empty"],
    feeds = ["https://nuget.dep-vendor.example/v3-flatcontainer"],
    use_public_sources = False,
)
nuget.from_lock(
    name = "dep_nuget",
    packages_lock_json = "//:tiny.lock.json",
    local_package_dirs = ["$PLAIN/config/pkgs"],
    use_public_sources = False,
)
MODULE
DEP_MODULE="bazel_dep(name = \"dep_mod\")
local_path_override(
    module_name = \"dep_mod\",
    path = \"$SHARED/dep\",
)"
fetch_shared() {
  local from_lock="$1" lock="$2" target="$3"
  write_tiny_module "$SHARED/root" "$from_lock" "$DEP_MODULE"
  cp "$lock" "$SHARED/root/packages.lock.json"
  cp "$lock" "$SHARED/dep/packages.lock.json"
  cp "$PLAIN/packages.lock.json" "$SHARED/dep/tiny.lock.json"
  echo "use_repo(nuget, \"${target%%//*}\", \"dep_nuget_tiny\")" | tr -d @ >>"$SHARED/root/MODULE.bazel"
  OUTPUT_BASES+=("$WORK/output base 20")
  (cd "$SHARED/root" && bazel --output_base="$WORK/output base 20" query \
    --repository_cache="$REPO_CACHE" "$target + @dep_nuget_tiny//:Tiny")
}
fetch_shared "local_package_dirs = [\"$PLAIN/config/pkgs\"],
    use_public_sources = False," "$PLAIN/packages.lock.json" @nuget_tiny//:Tiny
fetch_shared "feeds = [\"$PLAIN/feed\"],
    use_public_sources = False," "$PLAIN/packages.lock.json" @nuget_tiny//:Tiny
# A root that sets no sources keeps nuget.org.
write_module "$SHARED/polysharp" 'packages_lock_json = "//:packages.lock.json",'
fetch_shared "" "$SHARED/polysharp/packages.lock.json" @nuget_polysharp//:PolySharp

echo "--- two SDKs, a net8.0 library analyzes with only the newest SDK fetched"
mkdir -p "$WORK/two sdks"
cat >"$WORK/two sdks/MODULE.bazel" <<MODULE
bazel_dep(name = "rules_csharp")
local_path_override(
    module_name = "rules_csharp",
    path = "$RULES_CSHARP",
)

csharp = use_extension("@rules_csharp//csharp:extensions.bzl", "csharp")
csharp.toolchain(
    dotnet_versions = ["8.0.428", "10.0.116"],
)
MODULE
cat >"$WORK/two sdks/BUILD.bazel" <<'BUILD'
load("@rules_csharp//csharp:defs.bzl", "csharp_library")

csharp_library(
    name = "lib",
    srcs = ["Lib.cs"],
    target_framework = "net8.0",
)
BUILD
echo "public static class Lib { }" >"$WORK/two sdks/Lib.cs"
OUTPUT_BASES+=("$WORK/output base 18")
(cd "$WORK/two sdks" && bazel --output_base="$WORK/output base 18" cquery \
  --repository_cache="$WORK/sdk repo cache" //:lib)
fetched=$(ls "$WORK/output base 18/external" | grep -o 'dotnet_exec_[0-9_]*linux_x86_64$' | sort -u)
if [[ "$fetched" != dotnet_exec_10_0_116_linux_x86_64 ]]; then
  echo "FAIL: a net8.0 library fetched these SDKs instead of only 10.0.116:" $fetched >&2
  exit 1
fi

echo "PASS"
