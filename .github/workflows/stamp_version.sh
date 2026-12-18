#!/usr/bin/env bash
# Writes the release version into both modules and the README install pins before
# the archive is made, so the release tarball and BCR entry stay in sync.
set -euo pipefail
VERSION="$1"

# The version line inside module(), proto's rules_csharp dep, and README install pins.
sed -i -E "/^module\(/,/^\)/s/version = \"[^\"]+\"/version = \"${VERSION}\"/" MODULE.bazel proto/MODULE.bazel
sed -i -E "s/^bazel_dep\(name = \"rules_csharp\", version = \"[^\"]+\"\)$/bazel_dep(name = \"rules_csharp\", version = \"${VERSION}\")/" proto/MODULE.bazel README.md proto/README.md proto/csharp/defs.bzl
sed -i -E "s/^bazel_dep\(name = \"rules_csharp_proto\", version = \"[^\"]+\"\)$/bazel_dep(name = \"rules_csharp_proto\", version = \"${VERSION}\")/" proto/README.md proto/csharp/defs.bzl

# Fail if a file changed anywhere else, or if a line we need didn't take the version.
test "$(git diff -U0 MODULE.bazel | grep -c '^+[^+]')" -le 1
test "$(git diff -U0 proto/MODULE.bazel | grep -c '^+[^+]')" -le 2
test "$(git diff -U0 README.md | grep -c '^+[^+]')" -le 1
test "$(git diff -U0 proto/README.md | grep -c '^+[^+]')" -le 2
test "$(git diff -U0 proto/csharp/defs.bzl | grep -c '^+[^+]')" -le 2
grep -qx "    version = \"${VERSION}\"," MODULE.bazel
grep -qx "    version = \"${VERSION}\"," proto/MODULE.bazel
grep -qx "bazel_dep(name = \"rules_csharp\", version = \"${VERSION}\")" proto/MODULE.bazel
grep -qx "bazel_dep(name = \"rules_csharp\", version = \"${VERSION}\")" README.md
grep -qx "bazel_dep(name = \"rules_csharp\", version = \"${VERSION}\")" proto/README.md
grep -qx "bazel_dep(name = \"rules_csharp_proto\", version = \"${VERSION}\")" proto/README.md
grep -qx "bazel_dep(name = \"rules_csharp\", version = \"${VERSION}\")" proto/csharp/defs.bzl
grep -qx "bazel_dep(name = \"rules_csharp_proto\", version = \"${VERSION}\")" proto/csharp/defs.bzl
