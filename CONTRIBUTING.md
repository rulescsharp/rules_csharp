# Contributing

Thanks for helping with rules_csharp.

## Build and test

The repo uses Bzlmod only. There is no WORKSPACE file. Bazelisk reads `.bazelversion` and picks the right Bazel.

```shell
bazel test //...
cd examples && bazel test //...
cd proto && bazel test //...
```

`proto/` builds against the root module through `--override_module=rules_csharp=..`, set in `proto/.bazelrc`.

Check Starlark formatting and lint before you push. CI runs buildifier 10.3.0:

```shell
git ls-files | grep -E '(^|/)(BUILD|BUILD\.bazel|MODULE\.bazel|WORKSPACE|WORKSPACE\.bazel|REPO\.bazel|.*\.bzl|.*\.scl)$' \
  | grep -v '^examples/from_csproj/' > /tmp/starlark_files
xargs buildifier --mode=check < /tmp/starlark_files
xargs buildifier --mode=check --lint=warn \
  --warnings=-function-docstring-args,-function-docstring-return,-module-docstring,-bzl-visibility,-make-location \
  < /tmp/starlark_files
```

The BUILD files in `examples/from_csproj` are written by `sync --from-csproj` and checked byte for byte, so they are left out.

## Pull requests

- Open an issue first for larger changes so the approach can be agreed on.
- Write the test first. A bug fix comes with a test that fails before the fix, and a feature comes with tests that cover it.
- Keep the change small and focused on one problem.
- Update `docs/defs.md` with Stardoc when public attributes change. `//tests/analysis:docs_test` checks it.
- Keep the PR description short and say what changed and why.
- See [docs/deferred.md](docs/deferred.md) for capabilities that are out of scope for now.

## Security

Report security issues privately. See [SECURITY.md](SECURITY.md).
