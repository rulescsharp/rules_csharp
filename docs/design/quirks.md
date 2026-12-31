# Design: package and SDK quirks table

## Goal

Keep every place where the rules act on a specific NuGet package or project SDK in one table, so each case is easy to find, review and test.

## Table

`csharp/private/quirks.bzl` defines `QUIRKS`, a struct of rows. Rule logic in `csharp/private` reads rows and never names a package, assembly, SDK or framework itself.

- `sdks` has one row per value of the `sdk` attribute. A row lists what that SDK adds in MSBuild: shared frameworks, implicit usings, the Razor generator, the ASP.NET Core analyzers, MVC application parts, runtimeconfig properties, the bazel run content root, and the hosting reference its usings need.
- `implicit_usings` and `runtime_config` hold what every SDK adds.
- Package rows hold the file or id the rules look for and why: the xUnit v3 entry point, Microsoft.CodeAnalysis.NetAnalyzers taking over from the SDK's analyzers, the validations interceptors namespace, the testhost from Microsoft.NET.Test.Sdk, the Coverlet console, and the shared framework names.

Rows are plain data. Logic that reads them stays where it was, so a new package or SDK case is a new row plus, at most, one field read in the rule.

## Tests

Every row names a test in `tests/analysis/BUILD.bazel`. The SDK rows share `sdk_quirks_action_test`, which checks a target built with that SDK against its row and against the fields the other rows add. Package rows point at the analysis test that covers that package.

## Guard

`tools/check_quirks.py` runs in the Starlark CI job. It tokenizes `csharp/private/*.bzl` other than the table and the generated `sdk_versions.bzl`, and fails on any plain string literal that is a dotted Microsoft, System, MSTest, xUnit, NUnit, Coverlet, Grpc or Google name. Doc strings and source templates carry names inside longer text and pass. It also fails when a row names a test that does not exist.

## Not in the table yet

MSTest.Analyzers adds `globalconfigs/mstest-default.globalconfig` as an editorconfig through its buildTransitive targets. Bazel can't pass it the same way yet, because a package with no analyzers of its own, like MSTest.TestFramework, does not pass on the analyzers of its dependencies, so MSTest.Analyzers never reaches the compile. That needs its own change first.
