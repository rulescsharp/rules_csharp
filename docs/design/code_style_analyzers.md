# Design: code style analyzers

## Goal

Run the same C# code style checks during a Bazel build as `dotnet build`. All three projects of realworld-apps/aspnetcore-realworld-example-app set `EnforceCodeStyleInBuild`, and the conformance diff showed `dotnet only: analyzer:Microsoft.CodeAnalysis.CodeStyle.dll` and the three other code style analyzers.

## What dotnet build does

When `EnforceCodeStyleInBuild` is true, `Microsoft.NET.Sdk.Analyzers.targets` passes the four C# analyzers in the SDK's `codestyle/cs` directory to csc. `Microsoft.CodeAnalysis.CSharp.CodeStyle.targets` makes `EffectiveAnalysisLevelStyle` and `EnableCodeStyleSeverity` visible to analyzers. By default, the first is the target framework version and the second is empty.

## Rules

`enforce_code_style_in_build` is false by default. When set, the compile passes the toolchain's `code_style_analyzers` and writes those two properties to the generated build properties. `sync --from-csproj` sets the attribute from the evaluated project, and generated IDE projects set `EnforceCodeStyleInBuild` so the IDE's SDK runs the same analyzers.

## Alternatives

Running the code style analyzers for every target would change the compiler inputs and diagnostics of projects that leave them off. A separate attribute for each analyzer assembly is unnecessary because the SDK always passes all four together.

## Tests and compatibility

Analysis tests check the compiler arguments, inputs and generated properties. `//tests/integration/additional_files:code_style_test` reads the properties from compiled assemblies, and CI checks that a code style violation fails the build with IDE0022. Targets that don't set the attribute compile as before.
