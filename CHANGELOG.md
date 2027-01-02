# Changelog

All notable changes to rules_csharp are listed here by release tag.

## Unreleased

- Run the configuration binding generator that `Microsoft.Extensions.Configuration.Binder` ships when `enable_configuration_binding_generator` is on, the same as `dotnet build`. Before, only the ASP.NET Core targeting pack's copy ran, so a plain library with the property on still bound by reflection and failed trim and AOT analysis.
- Add `enforce_code_style_in_build`, which runs the SDK's C# code style analyzers like `dotnet build`, and carry `EnforceCodeStyleInBuild` through `sync --from-csproj` and into generated IDE projects.
- Add `publish_trimmed`, `enable_trim_analyzer`, `enable_aot_analyzer` and `enable_single_file_analyzer`, which pass the ILLink analyzers of the `Microsoft.NET.ILLink.Tasks` pack and the build properties they read, the same as `dotnet build` for trimmed, AOT and single-file apps, and make `sync --from-csproj` set them from the project. The toolchain downloads the pack of each SDK version like the reference packs, so a mirror with `use_public_sources = False` needs `microsoft.net.illink.tasks.<version>.nupkg` too. The compiler inputs of the webapiaot template now match, and blazorwasm gets the same analyzers.
- Carry `enable_request_delegate_generator` and `enable_configuration_binding_generator` into the IDE projects that `sync` writes, so the IDE runs the same ASP.NET Core generators as Bazel.
- Make `sync --bootstrap-lock` and `sync --from-csproj` restore each package for the target frameworks of the projects that use it when restoring every package for every framework fails with NU1202, such as a .NET 10 test package in a workspace that also has .NET 8 projects.
- Make `sync --from-csproj` pass the compiler platform from `PlatformTarget`, or the one the SDK infers from `RuntimeIdentifier` such as `anycpu` for Blazor WebAssembly, in `additional_compiler_options`.
- Pass the shared frameworks that a NuGet package declares in its nuspec `frameworkReferences` to everything that depends on the package, the same as `dotnet build`. `csharp_import` takes the new `framework_references` attribute for this.
- Add `enable_request_delegate_generator` and `enable_configuration_binding_generator`, which run the ASP.NET Core generators that the SDK turns on for trimmed and AOT apps, with their interceptors namespaces, and make `sync --from-csproj` set them from the project like `dotnet build` does.
- Try SDK, runtime, pack and NuGet package archive downloads up to three times when a transfer breaks off, like with `Premature EOF`. Bazel's downloader doesn't retry those on its own. The checksum is still checked on every attempt.
- Make `sync --from-csproj` put the code generated for `Protobuf` items in the project's `srcs` with the new `csharp_proto_sources` rule, so it compiles into the project's own assembly like `dotnet build` instead of a separate library. The compiler inputs of the grpc template now match.
- Compile a library `csharp_test` that gets `Microsoft.NET.Test.Sdk` as a program with the package's generated `Microsoft.NET.Test.Sdk.Program.cs`, the same as `dotnet build`. Set the new `generate_program_file = False` when the test's sources have their own `Main`, and `sync --from-csproj` writes it for `GenerateProgramFile` false. The compiler inputs of the xunit, nunit and mstest templates now match.
- Give the Razor generator each file's TargetPath in the generated build properties, under the file's absolute path, the same as `dotnet build`, instead of in a separate `.editorconfig` next to links to the Razor files. The Razor Pages, MVC, Blazor and Razor class library templates' compiler inputs now match.
- Generate `EmbeddedAttribute.cs` and `ValidatableTypeAttribute.cs`, and add the global using for `Microsoft.Extensions.Validation.Embedded`, for targets with `.razor` components on net10.0 and later, the same as the Razor SDK in `dotnet build`.
- Make `sync --from-csproj` write `proto_library` and the `csharp_proto_library` or `csharp_grpc_library` targets for `Protobuf` items, and add the generated library to the project's deps, so projects like the one `dotnet new grpc` writes build without edits.
- Generate MVC application part attributes for every referenced library or NuGet package that uses MVC, directly or through another library, in Web and Razor SDK executables, the same as `dotnet build`.
- Pass the global config that `MSTest.Analyzers` adds through its targets, `globalconfigs/mstest-default.globalconfig`, to targets that get the package, the same as `dotnet build`.
- Keep the package and SDK special cases of the rules in one table, `csharp/private/quirks.bzl`, with a test for each and a CI check that fails when rule logic names a package or SDK outside it.
- Pass the Razor source generator and, from `net10.0` on, the Roslyn tokenizer to every target with `sdk = "Microsoft.NET.Sdk.Web"` or `"Microsoft.NET.Sdk.Razor"`, also without Razor srcs, the same as `dotnet build`. The web template's compiler inputs now match.
- Pass analyzers from packages a project gets only through other packages, like the logging and options generators from `Microsoft.Extensions.Logging.Abstractions` under `Microsoft.Extensions.Hosting`. NuGet restore gives these to every project that references the package, directly or not.
- Pass the ASP.NET Core analyzers that the Web SDK adds, `Microsoft.AspNetCore.Analyzers` and `Microsoft.AspNetCore.Mvc.Analyzers`, to targets with `sdk = "Microsoft.NET.Sdk.Web"`, the same as `dotnet build`.
- Add five pinned open-source repositories to the conformance suite under `tests/conformance`.
- Pass the compiler flags the .NET SDK adds to every project: `NU1605` and, from `net7.0` on, `SYSLIB0011` as errors, and the `Microsoft.Extensions.Validation.Generated` interceptors namespace from `net10.0` on, with or without ASP.NET Core. Code that calls `BinaryFormatter` now fails to compile, the same as with `dotnet build`.
- Make `sync --from-csproj` carry over `.editorconfig` and global analyzer configs from other packages in the workspace, such as a root `.editorconfig` that dotnet build discovers.
- Make `sync --from-csproj` carry over `Compile` files from other packages in the workspace and export them from the packages that contain them.
- Make `sync --from-csproj` give an app or test project public visibility when another project references it, like a web app its integration tests reference.
- Make `sync --from-csproj` write the first target framework the rules build for a multi-targeted project, instead of one like `netstandard2.0` that it then flags.
- Make `sync` lock packages that a multi-targeted project references only for some target frameworks, such as in an `ItemGroup` conditioned on `TargetFramework`.
- Match NuGet package ids case-insensitively and write labels with the casing recorded in `packages.lock.json`.
- Keep the repo's `Directory.Build.props` and targets out of the `sync --bootstrap-lock` restore, so packages they add aren't duplicated and their warnings as errors don't fail it.
- Add a conformance suite under `tests/conformance` that builds 15 `dotnet new` templates with `dotnet build` and with Bazel, compares the compiler inputs, and publishes the pass rates. The results are in `docs/conformance.md`.
- Publish analysis time and retained heap for 500 to 4,000 libraries in `docs/performance.md`.
- Compare clean, no-op and incremental build times of Bazel and `dotnet build` on a 1,000-library workspace in `docs/performance.md`.
- Add a scale benchmark under `tools/bench/scale` that generates layered workspaces of 500 to 4,000 libraries and records analysis time, retained heap, clean, no-op and incremental builds.

## [v0.14.0] - 2026-12-23

- Compile `.razor` and `.cshtml` sources, and make Razor builds reproducible with shared reference pack repositories.
- Write BUILD files from csproj files with `sync --from-csproj`, and sync copied content, Razor class libraries and reruns.
- Evaluate csproj files in parallel in sync, and build a synced workspace in dotnet while carrying IDE project settings.
- Add assembly version, `runtime_config_options`, and analysis-time pack clash settlement.
- Expand `$(location)` in `additional_compiler_options`.
- Always fetch reference packs as nupkgs, never SDK archives.
- Build protos that share a file name and follow re-exported proto deps.
- Fix NuGet folder feeds, XML parsing, aborted vstest reports and SDK errors.
- Keep machine paths and IDE output out of synced projects, and run the root tests on every supported Bazel.
- Stamp README install pins on release and remove the `proto_moved` stubs.
- Expand the native platform matrix, gate the remote-cache benchmark, and test BCR entries on debian13 and ubuntu2404.

## [v0.13.0] - 2026-12-14

- Describe IDE projects from what each target compiled.
- Run the tests on a local NativeLink remote executor.

## [v0.12.0] - 2026-12-13

- Generate the same assembly info as dotnet build.

## [v0.11.1] - 2026-12-12

- Resolve files inside a data directory from the runfiles manifest.
- Point the install steps at rules_csharp 0.9.0.

## [v0.11.0] - 2026-12-11

- Fetch vstest only for tests.
- Keep compiling in CscWorker after an analyzer is rebuilt.

## [v0.10.0] - 2026-12-10

- Add `additional_files` and `Runfiles.EnvVars`, and fix test and apphost gaps.
- Print a `toolchain_resolution_debug` value that matches.

## [v0.9.0] - 2026-12-09

- Build every target framework with the newest SDK.

## [v0.8.1] - 2026-12-09

- Move the default SDKs to the December .NET security release.

## [v0.8.0] - 2026-12-08

- Generate IDE projects from the build graph.
- Generate proto C# in aspects with `proto_lang_toolchain`.
- Put install lines at the top of each release's notes.

## [v0.7.1] - 2026-12-07

- Keep CscWorker analyzer loaders and reload rebuilt analyzers.

## [v0.7.0] - 2026-12-06

- Add `csharp_common.compile` for custom rules.
- Add NuGet lock pins, Project entries, source mapping and `bazel run` for dotnet.

## [v0.6.0] - 2026-12-05

- Split the .NET toolchain so cross builds skip the target SDK, and build CscWorker for every exec platform.
- Support net11.0 and build with the latest SDK patches.
- Ship the .NET runtime with each `csharp_binary`, and run it as a build tool and straight from bazel-bin.
- Add a public C# runfiles library with `Create` and `Rlocation`.
- Compile `-c opt` like Release, allow unsafe code, and write XML docs with `generate_documentation_file`.
- Add `additional_compiler_options` as an escape hatch for extra csc flags.
- Generate real gRPC code in `csharp_grpc_library`.
- Match dotnet build defines, runtimeconfig defaults, and default warnings and analyzers.
- Run the source generators that ship in the targeting packs, and ship culture resources as satellite assemblies.
- Fix runfiles, content, native library and framework reference handling, and keep one copy of a library built for two frameworks.
- Read every source in a `nuget_config`, pick NuGet runtime files along the RID fallback chain, and match restore for package assets.
- Compile the same way outside the persistent worker, run compiles in parallel, and pass the toolchain to toolchain actions for auto exec groups.
- Fail at analysis when a `csharp_proto_library` misses an imported proto, and release rules_csharp_proto against the rules_csharp of the same tag.
- Pin Bazel 9.3.1 and keep the lockfiles current.

## [v0.5.0] - 2026-11-04

- Carry framework references and runfiles to dependents, and let targets set their assembly name.
- Shard library-mode tests and write per-test results to test.xml.
- Download only from your own mirrors and feeds when you turn off public sources.

## [v0.4.0] - 2026-11-02

- Move proto rules into the separate rules_csharp_proto module.
- Check signed NuGet packages against their lock contentHash.
- Run protoc from the proto toolchain in rules_csharp_proto.
- Support Windows and test Bazel 7, 8 and 9 in CI.

## [v0.3.0] - 2026-11-01

- Collect real coverage for `csharp_test` with Coverlet.
- Pick the toolchain from `target_framework`.
- Set `DOTNET_ROOT` for `bazel run` of `csharp_binary`.
- Publish to BCR without archive attestations.

## [v0.2.1] - 2026-10-31

- Map the real execroot in `-pathmap` so outputs are reproducible.
- Make stardoc and the test nuget extension dev dependencies.
- Register Apple C++ toolchains only as a dev dependency.
- Open BCR publish PRs ready for review.

## [v0.2.0] - 2026-10-14

- Add osx-x64 host support and Windows runfiles manifest resolution.
- Use CscWorker.bat on Windows and populate System32 in the toolchain PATH.
- Register default Bzlmod toolchains and enforce a relocatable sandbox environment.
- Synthesize implicit usings, assembly info and resources, and add gRPC rules.
- Pin SDK digests, wire the multiplex worker, and add the AspNetCore.App pack.
- Add a csproj lockfile bootstrapper and an enterprise integration test suite.
- Configure BCR publishing.

## [v0.1.0] - 2026-10-14

- Initial release.
- Hermetic .NET SDK and runtime pack repository rules, with air-gapped mirror URLs and netrc authentication.
- `csharp_library`, `csharp_binary` and `csharp_test`, compiled through csc response files with reference assemblies and a persistent multiplex csc worker.
- Apphost patching and runtimeconfig generation for binaries.
- NuGet packages from `packages.lock.json` with SRI verification, multi-feed fallback and analyzer binding.
- Bidirectional csproj and BUILD file synchronizer.
- Stardoc reference and BCR release workflows.
