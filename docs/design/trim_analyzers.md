# Design: trim and AOT analyzers

## Goal

Report the trimming, native AOT and single-file warnings that `dotnet build` reports for a trimmed or AOT project, with the same compiler inputs.

## What dotnet build does

`PublishTrimmed`, `PublishAot`, `PublishSingleFile`, `IsTrimmable` and `IsAotCompatible` turn on `EnableTrimAnalyzer`, `EnableAotAnalyzer` and `EnableSingleFileAnalyzer` in the SDK's `Microsoft.NET.Sdk.Analyzers.targets`. `PublishAot` also turns on `PublishTrimmed`. Any of these makes the SDK reference the `Microsoft.NET.ILLink.Tasks` package at the version `KnownILLinkPack` lists for the target framework, which is the version of its targeting pack. Restore passes the two dlls under `analyzers/dotnet/cs` to csc, and the package's `Microsoft.NET.ILLink.Analyzers.props` makes the three properties and a few more compiler visible, so they open the generated build properties, empty unless set.

A trimmed app can still turn trim analysis off. The Blazor WebAssembly SDK does, so its apps get the analyzers with `EnableTrimAnalyzer` false.

## Rules

`publish_trimmed` and the three `enable_*_analyzer` attributes carry those MSBuild properties. Any of them passes the analyzers of the toolchain's `trim_analyzers` and writes the properties at the top of the build properties, like the SDK. A trimmed target without `enable_trim_analyzer` writes `EnableTrimAnalyzer` as false, since the SDK would have turned it on otherwise. `csharp/private/quirks.bzl` lists the properties, with the two that the .NET 10 pack added. `sync --from-csproj` reads the evaluated properties, so the SDK's own conditions decide.

## Pack

The extension downloads the pack once per SDK version next to the reference packs, pinned in `sdk_versions.bzl`, from the mirrors and then nuget.org. A custom SDK version whose `sdk_checksums` leave the pack out gets an empty repository, and a target that needs the analyzers then fails with the nupkg to pin. The rules use only the pack's analyzers, not its trimming tasks.

## Alternatives

Adding the analyzers to every compile would change the compiler inputs of projects that don't trim. Deriving all three analyzer settings from `publish_trimmed` would not cover Blazor WebAssembly, which trims with trim analysis off, or libraries that only set `IsTrimmable` or `IsAotCompatible`.

## Tests and compatibility

Analysis tests check the compiler arguments and generated properties. `//tests/integration/additional_files:trim_properties_test` reads those properties from compiled assemblies, and CI checks that a library with trimming warnings fails to build with the ILLink errors. Targets that don't set the new attributes compile as before. The toolchain fetches the ILLink pack along with the reference packs, so an offline mirror also needs that pack.
