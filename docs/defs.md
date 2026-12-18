<!-- Generated with Stardoc: http://skydoc.bazel.build -->

Public API for rules_csharp.

Works with Bazel 7.2 or newer with Bzlmod, on Linux, macOS and Windows.

Compiled assemblies and pdbs record source paths under `/_/` instead of the absolute build path, so
outputs are identical across machines and sandboxes. Map `/_/` to the workspace root in a debugger to
step into sources.

`csharp_proto_library` and `csharp_grpc_library` live in the separate `rules_csharp_proto` module, so
the core module pulls in no protobuf. See [rules_csharp_proto](../proto/README.md) for setup. The old names
remain as stubs that fail the build with migration steps.

The `csharp_ide` aspect and `CSharpIdeInfo` provider live in [`//csharp:ide.bzl`](../csharp/ide.bzl).
They describe each C# target the way an IDE project needs it, and `@rules_csharp//csharp:sync` writes
the projects.

<a id="csharp_analyzer_import"></a>

## csharp_analyzer_import

<pre>
load("@rules_csharp//csharp:defs.bzl", "csharp_analyzer_import")

csharp_analyzer_import(<a href="#csharp_analyzer_import-name">name</a>, <a href="#csharp_analyzer_import-analysis_level_configs">analysis_level_configs</a>, <a href="#csharp_analyzer_import-analyzers">analyzers</a>, <a href="#csharp_analyzer_import-dlls">dlls</a>, <a href="#csharp_analyzer_import-nuget_package">nuget_package</a>)
</pre>

Imports precompiled Roslyn analyzer and source generator assemblies.

**ATTRIBUTES**


| Name  | Description | Type | Mandatory | Default |
| :------------- | :------------- | :------------- | :------------- | :------------- |
| <a id="csharp_analyzer_import-name"></a>name |  A unique name for this target.   | <a href="https://bazel.build/concepts/labels#target-names">Name</a> | required |  |
| <a id="csharp_analyzer_import-analysis_level_configs"></a>analysis_level_configs |  The `analysislevel_<N>_default.globalconfig` files of the Microsoft.CodeAnalysis.NetAnalyzers package. A compile passes the one for its target framework, like the package's targets in dotnet build.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_analyzer_import-analyzers"></a>analyzers |  Precompiled Roslyn analyzer DLL files.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_analyzer_import-dlls"></a>dlls |  Precompiled implementation assembly DLL files.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_analyzer_import-nuget_package"></a>nuget_package |  The NuGet package this target comes from, as `<id>/<version>`. NuGet package repositories set it, so a compile can settle a file that the package and a targeting pack both ship from the pack's PackageOverrides.txt, like dotnet build.   | String | optional |  `""`  |


<a id="csharp_analyzer_library"></a>

## csharp_analyzer_library

<pre>
load("@rules_csharp//csharp:defs.bzl", "csharp_analyzer_library")

csharp_analyzer_library(<a href="#csharp_analyzer_library-name">name</a>, <a href="#csharp_analyzer_library-deps">deps</a>, <a href="#csharp_analyzer_library-srcs">srcs</a>, <a href="#csharp_analyzer_library-data">data</a>, <a href="#csharp_analyzer_library-resources">resources</a>, <a href="#csharp_analyzer_library-additional_compiler_options">additional_compiler_options</a>,
                        <a href="#csharp_analyzer_library-additional_files">additional_files</a>, <a href="#csharp_analyzer_library-allow_unsafe_blocks">allow_unsafe_blocks</a>, <a href="#csharp_analyzer_library-analyzers">analyzers</a>, <a href="#csharp_analyzer_library-compile_refs">compile_refs</a>, <a href="#csharp_analyzer_library-content">content</a>,
                        <a href="#csharp_analyzer_library-copy_to_output">copy_to_output</a>, <a href="#csharp_analyzer_library-defines">defines</a>, <a href="#csharp_analyzer_library-dlls">dlls</a>, <a href="#csharp_analyzer_library-editorconfig_files">editorconfig_files</a>, <a href="#csharp_analyzer_library-exports">exports</a>,
                        <a href="#csharp_analyzer_library-framework_references">framework_references</a>, <a href="#csharp_analyzer_library-generate_assembly_info">generate_assembly_info</a>, <a href="#csharp_analyzer_library-generate_documentation_file">generate_documentation_file</a>,
                        <a href="#csharp_analyzer_library-implicit_usings">implicit_usings</a>, <a href="#csharp_analyzer_library-internals_visible_to">internals_visible_to</a>, <a href="#csharp_analyzer_library-langversion">langversion</a>, <a href="#csharp_analyzer_library-native_libs">native_libs</a>, <a href="#csharp_analyzer_library-nowarn">nowarn</a>,
                        <a href="#csharp_analyzer_library-nuget_package">nuget_package</a>, <a href="#csharp_analyzer_library-nullable">nullable</a>, <a href="#csharp_analyzer_library-output_assembly">output_assembly</a>, <a href="#csharp_analyzer_library-plugins">plugins</a>, <a href="#csharp_analyzer_library-reference_aliases">reference_aliases</a>,
                        <a href="#csharp_analyzer_library-runtime_dlls">runtime_dlls</a>, <a href="#csharp_analyzer_library-sdk">sdk</a>, <a href="#csharp_analyzer_library-target_framework">target_framework</a>, <a href="#csharp_analyzer_library-target_type">target_type</a>, <a href="#csharp_analyzer_library-usings">usings</a>, <a href="#csharp_analyzer_library-version">version</a>,
                        <a href="#csharp_analyzer_library-warn_as_error">warn_as_error</a>, <a href="#csharp_analyzer_library-warning_level">warning_level</a>)
</pre>

Compiles Roslyn analyzer or source generator assemblies.

**ATTRIBUTES**


| Name  | Description | Type | Mandatory | Default |
| :------------- | :------------- | :------------- | :------------- | :------------- |
| <a id="csharp_analyzer_library-name"></a>name |  A unique name for this target.   | <a href="https://bazel.build/concepts/labels#target-names">Name</a> | required |  |
| <a id="csharp_analyzer_library-deps"></a>deps |  Direct dependency libraries.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_analyzer_library-srcs"></a>srcs |  Source files to compile: C# (`.cs`), Razor components (`.razor`) and Razor pages and views (`.cshtml`). Razor files compile with the SDK's Razor source generator, the same as `sdk = "Microsoft.NET.Sdk.Web"` in dotnet build, under the namespace of `output_assembly` and their path in the package. Like dotnet build, a web `csharp_binary` or `csharp_test` names each library it depends on that has `.cshtml` files as an MVC application part, so `MapRazorPages` serves its pages. Scoped CSS and static web assets are not built.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_analyzer_library-data"></a>data |  Files and targets needed at run time. Their files and runfiles join the runfiles of this target and of every executable that depends on it, along with the `content` of libraries it depends on.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_analyzer_library-resources"></a>resources |  Files to embed in the assembly, the same as MSBuild `EmbeddedResource`, each mapped to its manifest resource name. An empty name defaults to `<output_assembly>.<file name>`. A `.resx` file is compiled to `.resources` first and its default name ends in `.resources`, so `new ResourceManager("<output_assembly>.Strings", assembly)` reads `Strings.resx`. Like dotnet build, a culture specific file such as `Strings.fr.resx` goes into the satellite assembly `fr/<output_assembly>.resources.dll` instead, named `<output_assembly>.Strings.fr.resources` by default, so that ResourceManager returns its strings for the `fr` culture. A name whose part before `.resx` is not a culture, such as `Strings.dev.resx`, stays in the main assembly. Only string entries are supported in `.resx` files, and an entry with a `type` or `mimetype` fails the build.   | <a href="https://bazel.build/rules/lib/dict">Dictionary: Label -> String</a> | optional |  `{}`  |
| <a id="csharp_analyzer_library-additional_compiler_options"></a>additional_compiler_options |  Extra `csc` tokens appended after the rule's own flags, the same as MSBuild `AdditionalOptions`. Each entry is one token such as `-checked+` or `-highentropyva-`. `$(location)` of a file in `additional_files` expands to its path, as in `-keyfile:$(location key.snk)`. Prefer the dedicated attributes (`defines`, `nowarn`, `langversion`, `warning_level`, `warn_as_error`) when they cover the flag. Empty entries and response files that start with `@` fail analysis.   | List of strings | optional |  `[]`  |
| <a id="csharp_analyzer_library-additional_files"></a>additional_files |  Files that analyzers and source generators read, such as `BannedSymbols.txt`, `PublicAPI.Shipped.txt` or `stylecop.json`, passed to the compiler with `-additionalfile`, the same as MSBuild `AdditionalFiles` items. They are inputs of the compile, so an edit recompiles and a sandbox or remote executor sees them. This target only. Dependents don't get them.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_analyzer_library-allow_unsafe_blocks"></a>allow_unsafe_blocks |  Allows `unsafe` code, the same as MSBuild `AllowUnsafeBlocks`. Without it the compiler rejects any `unsafe` block or member with CS0227.   | Boolean | optional |  `False`  |
| <a id="csharp_analyzer_library-analyzers"></a>analyzers |  Precompiled Roslyn analyzer DLL files.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_analyzer_library-compile_refs"></a>compile_refs |  Precompiled reference assembly DLL files.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_analyzer_library-content"></a>content |  Like a library's `content`, when this target is in `deps`. Unused through `plugins`.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_analyzer_library-copy_to_output"></a>copy_to_output |  Like a library's `copy_to_output`, when this target is in `deps`. Unused through `plugins`.   | <a href="https://bazel.build/rules/lib/dict">Dictionary: Label -> String</a> | optional |  `{}`  |
| <a id="csharp_analyzer_library-defines"></a>defines |  Preprocessor symbols to define during compilation, the same as MSBuild `DefineConstants`. Every compilation mode except `-c opt` also defines `DEBUG` and `TRACE`, like the MSBuild Debug configuration. `-c opt` defines `TRACE` and `RELEASE` and turns on optimizations, like the Release configuration. Like dotnet build, every target also gets the symbols of its target framework: `NET`, `NETCOREAPP`, `NET<major>_0`, `NET5_0_OR_GREATER` up to `NET<major>_0_OR_GREATER`, and `NETCOREAPP1_0_OR_GREATER` up to `NETCOREAPP3_1_OR_GREATER`. So a `net8.0` target defines `NET8_0` and `NET8_0_OR_GREATER` but not `NET9_0_OR_GREATER`.   | List of strings | optional |  `[]`  |
| <a id="csharp_analyzer_library-dlls"></a>dlls |  Precompiled implementation assembly DLL files.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_analyzer_library-editorconfig_files"></a>editorconfig_files |  `.editorconfig` and global analyzer config files passed to the compiler with `-analyzerconfig`, the same as MSBuild `EditorConfigFiles` items. Sections such as `[*.cs]` match source paths under the directory of the file, so keep a `.editorconfig` next to or above the sources it covers. Severity settings such as `dotnet_diagnostic.CS8618.severity = none` apply to compiler warnings and to the SDK's CA analyzers, which every target runs like dotnet build. Other analyzer rules take effect only when their package is in `plugins` or `deps`.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_analyzer_library-exports"></a>exports |  Dependencies exported to downstream consumers.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_analyzer_library-framework_references"></a>framework_references |  Shared frameworks this target uses, the same as MSBuild `FrameworkReference` items. The only supported value is `"Microsoft.AspNetCore.App"`, since `Microsoft.NETCore.App` is always referenced. A target gets the framework's reference assemblies at compile time, and everything that depends on it gets them too, so an executable lists the framework in its runtimeconfig.json and the runtime loads it. `sdk = "Microsoft.NET.Sdk.Web"` implies `"Microsoft.AspNetCore.App"`.   | List of strings | optional |  `[]`  |
| <a id="csharp_analyzer_library-generate_assembly_info"></a>generate_assembly_info |  Generate `AssemblyCompany`, `AssemblyConfiguration`, `AssemblyTitle`, `AssemblyProduct`, `AssemblyVersion`, `AssemblyFileVersion` and `AssemblyInformationalVersion` attributes, like MSBuild `GenerateAssemblyInfo`. Company, title and product are the assembly name, the configuration is `Release` under `-c opt` and `Debug` otherwise, and the three versions come from `version`. Set it to False to declare them in a source instead, for example one from a stamped genrule. A target that declares one of these attributes itself needs `generate_assembly_info = False`. The `TargetFramework` and `InternalsVisibleTo` attributes are generated either way.   | Boolean | optional |  `True`  |
| <a id="csharp_analyzer_library-generate_documentation_file"></a>generate_documentation_file |  Writes the `///` comments to `<assembly>.xml` next to the dll, the same as MSBuild `GenerateDocumentationFile`. IDEs read that file to show the docs for anyone who references the assembly. Like MSBuild, the compiler then warns with CS1591 for each public member that has no `///` comment, which fails the build under `warn_as_error` unless `nowarn` lists it.   | Boolean | optional |  `False`  |
| <a id="csharp_analyzer_library-implicit_usings"></a>implicit_usings |  Synthesize implicit global usings namespace imports.   | Boolean | optional |  `True`  |
| <a id="csharp_analyzer_library-internals_visible_to"></a>internals_visible_to |  Friend assembly names, the same as MSBuild `InternalsVisibleTo` items. Each friend compiles against a reference assembly that keeps internal members. Every other dependent compiles against a public reference assembly without them, so an internal edit only recompiles the friends.   | List of strings | optional |  `[]`  |
| <a id="csharp_analyzer_library-langversion"></a>langversion |  C# language version, the same as MSBuild `LangVersion`, such as `13`, `latest` or `preview`. Unset, it is the default C# version of the target framework like dotnet build, so `net8.0` compiles as C# 12 and `net10.0` as C# 14, whichever SDK compiles. See [C# language versioning](https://learn.microsoft.com/dotnet/csharp/language-reference/language-versioning).   | String | optional |  `""`  |
| <a id="csharp_analyzer_library-native_libs"></a>native_libs |  Shared libraries for `DllImport`, such as a `cc_shared_library`. They land next to the app's dll, with the shared libraries in their runfiles, for every app that depends on this target. A plain `cc_library` needs a `cc_shared_library` around it.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_analyzer_library-nowarn"></a>nowarn |  Compiler diagnostic codes to suppress, the same as MSBuild `NoWarn`. CS1701 and CS1702 are always suppressed like in MSBuild, so a target on a newer framework than its dependencies builds quietly.   | List of strings | optional |  `[]`  |
| <a id="csharp_analyzer_library-nuget_package"></a>nuget_package |  The NuGet package this target comes from, as `<id>/<version>`. NuGet package repositories set it, so a compile can settle a file that the package and a targeting pack both ship from the pack's PackageOverrides.txt, like dotnet build.   | String | optional |  `""`  |
| <a id="csharp_analyzer_library-nullable"></a>nullable |  Nullable context, the same as MSBuild `Nullable`: `enable`, `disable`, `warnings` or `annotations`. The default `enable` matches the `dotnet new` templates. A project with no `<Nullable>` compiles with `disable`, so set `nullable = "disable"` for code that has not moved to nullable reference types.   | String | optional |  `"enable"`  |
| <a id="csharp_analyzer_library-output_assembly"></a>output_assembly |  Name of the compiled assembly, the same as MSBuild `AssemblyName`. Defaults to the target name, or its last part when the name has a slash. It names the dll, pdb and reference assembly, and for executables the runtimeconfig.json and deps.json, and it is the default prefix of embedded resource names. The executable Bazel runs keeps the target name. Two assemblies with the same name can't load into one app, so an executable fails analysis when two of its assemblies share a name and one of them is built from sources.   | String | optional |  `""`  |
| <a id="csharp_analyzer_library-plugins"></a>plugins |  Roslyn analyzer and generator plugins.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_analyzer_library-reference_aliases"></a>reference_aliases |  Extern aliases for targets in `deps`, the same as MSBuild `Aliases` on a `PackageReference` or `ProjectReference`. Each value is a comma separated list of alias names, and `global` keeps the reference in the global namespace too. For example `{"@nuget//:System.Collections.Immutable": "global,SCI"}` lets the sources write `extern alias SCI;`. The aliases apply to the target's own assemblies, not to those of its dependencies.   | <a href="https://bazel.build/rules/lib/dict">Dictionary: Label -> String</a> | optional |  `{}`  |
| <a id="csharp_analyzer_library-runtime_dlls"></a>runtime_dlls |  Precompiled runtime implementation assembly DLL files.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_analyzer_library-sdk"></a>sdk |  Project SDK the target follows, the same as the `Sdk` of an MSBuild project. `Microsoft.NET.Sdk.Web` adds the ASP.NET Core implicit usings, references `Microsoft.AspNetCore.App` and, for an executable, turns on server garbage collection (MSBuild `ServerGarbageCollection`) in its runtimeconfig.json, which `runtime_config_options` can override. Other executables use workstation garbage collection and the default roll forward, which stays on their own .NET major version, like dotnet build. `Microsoft.NET.Sdk.Worker` adds the Microsoft.Extensions hosting usings and, as in MSBuild, no reference, so the target also needs `framework_references = ["Microsoft.AspNetCore.App"]` or the Microsoft.Extensions.Hosting NuGet package.   | String | optional |  `"Microsoft.NET.Sdk"`  |
| <a id="csharp_analyzer_library-target_framework"></a>target_framework |  Target framework moniker, one of net8.0, net9.0, net10.0, net11.0. Picks the SDK, reference pack, and runtime the target builds and runs against, so its .NET version must be listed in `dotnet_versions` of `csharp.toolchain`. When unset, the target uses the framework of the target that depends on it, or the newest version in the root module's `dotnet_versions` when built directly. A library left unset that a dependent builds for a framework other than that default writes its outputs to `<name>_<framework>/`, like `bin/<framework>` in dotnet build, so one app can use it built for two frameworks. So a binary pinned to another framework, or `--//csharp/settings:target_framework`, moves the libraries it builds under `<name>_<framework>/`. An app that gets a library built for two frameworks compiles against, loads and stages the copy built for its own framework, else the first in dependency order. A dependency can't target a newer framework than the target that uses it.   | String | optional |  `""`  |
| <a id="csharp_analyzer_library-target_type"></a>target_type |  Compiler target type output flag.   | String | optional |  `"library"`  |
| <a id="csharp_analyzer_library-usings"></a>usings |  Namespaces imported into every source file, the same as MSBuild `<Using Include="..." />` items. Only namespaces work here, not the `Alias` or `Static` forms of those items. They are written as `global using` directives next to the implicit usings, and also when `implicit_usings = False`.   | List of strings | optional |  `[]`  |
| <a id="csharp_analyzer_library-version"></a>version |  Version of the assembly, the same as MSBuild `Version`, for example `2.3.4` or `2.3.4-beta.1`. Like dotnet build, `AssemblyInformationalVersion` is this value, and `AssemblyVersion` and `AssemblyFileVersion` are its numeric part before `-` or `+` padded to four numbers, `2.3.4.0`. Used when `generate_assembly_info` is True.   | String | optional |  `"1.0.0"`  |
| <a id="csharp_analyzer_library-warn_as_error"></a>warn_as_error |  Treat compiler warnings as errors, the same as MSBuild `TreatWarningsAsErrors`. Warnings that `nowarn` suppresses, and CS1701 and CS1702, never fail the build.   | Boolean | optional |  `False`  |
| <a id="csharp_analyzer_library-warning_level"></a>warning_level |  Compiler warning level, the same as MSBuild `WarningLevel`. The default `-1` uses the major version of the target framework like dotnet build, so `net10.0` compiles with `-warn:10` and reports the [warning waves](https://learn.microsoft.com/dotnet/csharp/language-reference/compiler-messages/warning-waves) up to .NET 10. Set `4` to report only the warnings from before warning waves. That drops only the newer CS warning waves. The SDK's CA rules still run, and each one is silenced with `dotnet_diagnostic.<id>.severity = none` in `editorconfig_files`.   | Integer | optional |  `-1`  |


<a id="csharp_binary"></a>

## csharp_binary

<pre>
load("@rules_csharp//csharp:defs.bzl", "csharp_binary")

csharp_binary(<a href="#csharp_binary-name">name</a>, <a href="#csharp_binary-deps">deps</a>, <a href="#csharp_binary-srcs">srcs</a>, <a href="#csharp_binary-data">data</a>, <a href="#csharp_binary-resources">resources</a>, <a href="#csharp_binary-additional_compiler_options">additional_compiler_options</a>, <a href="#csharp_binary-additional_files">additional_files</a>,
              <a href="#csharp_binary-allow_unsafe_blocks">allow_unsafe_blocks</a>, <a href="#csharp_binary-content">content</a>, <a href="#csharp_binary-copy_to_output">copy_to_output</a>, <a href="#csharp_binary-defines">defines</a>, <a href="#csharp_binary-editorconfig_files">editorconfig_files</a>, <a href="#csharp_binary-env">env</a>, <a href="#csharp_binary-exports">exports</a>,
              <a href="#csharp_binary-framework_references">framework_references</a>, <a href="#csharp_binary-generate_assembly_info">generate_assembly_info</a>, <a href="#csharp_binary-generate_documentation_file">generate_documentation_file</a>,
              <a href="#csharp_binary-implicit_usings">implicit_usings</a>, <a href="#csharp_binary-internals_visible_to">internals_visible_to</a>, <a href="#csharp_binary-langversion">langversion</a>, <a href="#csharp_binary-native_libs">native_libs</a>, <a href="#csharp_binary-nowarn">nowarn</a>, <a href="#csharp_binary-nullable">nullable</a>,
              <a href="#csharp_binary-output_assembly">output_assembly</a>, <a href="#csharp_binary-plugins">plugins</a>, <a href="#csharp_binary-reference_aliases">reference_aliases</a>, <a href="#csharp_binary-runtime_config_options">runtime_config_options</a>, <a href="#csharp_binary-sdk">sdk</a>,
              <a href="#csharp_binary-target_framework">target_framework</a>, <a href="#csharp_binary-target_type">target_type</a>, <a href="#csharp_binary-usings">usings</a>, <a href="#csharp_binary-version">version</a>, <a href="#csharp_binary-warn_as_error">warn_as_error</a>, <a href="#csharp_binary-warning_level">warning_level</a>)
</pre>

Compiles a C# executable and stamps the native application host binary.

The app runs on the toolchain's .NET runtime without an installed .NET, under `bazel run`, as a tool in
`genrule`, `run_binary` or another rule's action, and straight from `bazel-bin`, on every platform and
for every `target_framework`. The binary's `<name>_/dotnet` directory holds links to the runtime files, and the
apphost looks there and nowhere else, so `DOTNET_ROOT` and an installed .NET never matter. The
apphost comes from the newest configured .NET version, which must be .NET 9 or later. The runtime, its `dotnet` and
the apphost are the target platform's, so a cross build doesn't download that platform's SDK. `deps.json` and
`runtimeconfig.json` stay framework dependent. A copy of the binary outside `bazel-bin` needs its
`<name>_` directory with it.

On Linux, .NET keeps the files behind a named `Mutex` or `Semaphore` under `XDG_RUNTIME_DIR`, and a Bazel
action doesn't have that variable. A tool that opens one, itself or through a library like log4net, then fails
in a sandboxed action with `System.IO.IOException: Read-only file system` on a path under `~/.dotnet/corefx`.
Give its action a writable directory: `env = {"XDG_RUNTIME_DIR": "/tmp"}` on `run_binary`, or a `genrule`
`cmd` that starts with `XDG_RUNTIME_DIR=$${TMPDIR:-/tmp}`.

With `sdk` set to `Microsoft.NET.Sdk.Web` or `Microsoft.NET.Sdk.Worker`, `bazel run` also sets `DOTNET_CONTENTROOT`
to the app's own directory, where `content` files land, so `appsettings.json` and `wwwroot` load as they
do from a `dotnet publish` folder. A value in `env`, or a content root the app sets itself, wins.

**ATTRIBUTES**


| Name  | Description | Type | Mandatory | Default |
| :------------- | :------------- | :------------- | :------------- | :------------- |
| <a id="csharp_binary-name"></a>name |  A unique name for this target.   | <a href="https://bazel.build/concepts/labels#target-names">Name</a> | required |  |
| <a id="csharp_binary-deps"></a>deps |  Direct dependency libraries.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_binary-srcs"></a>srcs |  Source files to compile: C# (`.cs`), Razor components (`.razor`) and Razor pages and views (`.cshtml`). Razor files compile with the SDK's Razor source generator, the same as `sdk = "Microsoft.NET.Sdk.Web"` in dotnet build, under the namespace of `output_assembly` and their path in the package. Like dotnet build, a web `csharp_binary` or `csharp_test` names each library it depends on that has `.cshtml` files as an MVC application part, so `MapRazorPages` serves its pages. Scoped CSS and static web assets are not built.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_binary-data"></a>data |  Files and targets needed at run time. Their files and runfiles join the runfiles of this target and of every executable that depends on it, along with the `content` of libraries it depends on.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_binary-resources"></a>resources |  Files to embed in the assembly, the same as MSBuild `EmbeddedResource`, each mapped to its manifest resource name. An empty name defaults to `<output_assembly>.<file name>`. A `.resx` file is compiled to `.resources` first and its default name ends in `.resources`, so `new ResourceManager("<output_assembly>.Strings", assembly)` reads `Strings.resx`. Like dotnet build, a culture specific file such as `Strings.fr.resx` goes into the satellite assembly `fr/<output_assembly>.resources.dll` instead, named `<output_assembly>.Strings.fr.resources` by default, so that ResourceManager returns its strings for the `fr` culture. A name whose part before `.resx` is not a culture, such as `Strings.dev.resx`, stays in the main assembly. Only string entries are supported in `.resx` files, and an entry with a `type` or `mimetype` fails the build.   | <a href="https://bazel.build/rules/lib/dict">Dictionary: Label -> String</a> | optional |  `{}`  |
| <a id="csharp_binary-additional_compiler_options"></a>additional_compiler_options |  Extra `csc` tokens appended after the rule's own flags, the same as MSBuild `AdditionalOptions`. Each entry is one token such as `-checked+` or `-highentropyva-`. `$(location)` of a file in `additional_files` expands to its path, as in `-keyfile:$(location key.snk)`. Prefer the dedicated attributes (`defines`, `nowarn`, `langversion`, `warning_level`, `warn_as_error`) when they cover the flag. Empty entries and response files that start with `@` fail analysis.   | List of strings | optional |  `[]`  |
| <a id="csharp_binary-additional_files"></a>additional_files |  Files that analyzers and source generators read, such as `BannedSymbols.txt`, `PublicAPI.Shipped.txt` or `stylecop.json`, passed to the compiler with `-additionalfile`, the same as MSBuild `AdditionalFiles` items. They are inputs of the compile, so an edit recompiles and a sandbox or remote executor sees them. This target only. Dependents don't get them.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_binary-allow_unsafe_blocks"></a>allow_unsafe_blocks |  Allows `unsafe` code, the same as MSBuild `AllowUnsafeBlocks`. Without it the compiler rejects any `unsafe` block or member with CS0227.   | Boolean | optional |  `False`  |
| <a id="csharp_binary-content"></a>content |  Static files placed next to the assembly at their path relative to their package, so `wwwroot/css/app.css` lands at `wwwroot/css/app.css`. Same as MSBuild `Content` items with `CopyToOutputDirectory`. The `content` of libraries this target depends on lands the same way, and this target's own file wins when both use one path. Two libraries with different files at one path fail at analysis. Use `copy_to_output` to pick another path.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_binary-copy_to_output"></a>copy_to_output |  Files mapped to paths in the app directory, the same as MSBuild items with `CopyToOutputDirectory` and a `Link` path. An empty path keeps the file name. On a library they land in the app directory of every `csharp_binary` and `csharp_test` that depends on it.   | <a href="https://bazel.build/rules/lib/dict">Dictionary: Label -> String</a> | optional |  `{}`  |
| <a id="csharp_binary-defines"></a>defines |  Preprocessor symbols to define during compilation, the same as MSBuild `DefineConstants`. Every compilation mode except `-c opt` also defines `DEBUG` and `TRACE`, like the MSBuild Debug configuration. `-c opt` defines `TRACE` and `RELEASE` and turns on optimizations, like the Release configuration. Like dotnet build, every target also gets the symbols of its target framework: `NET`, `NETCOREAPP`, `NET<major>_0`, `NET5_0_OR_GREATER` up to `NET<major>_0_OR_GREATER`, and `NETCOREAPP1_0_OR_GREATER` up to `NETCOREAPP3_1_OR_GREATER`. So a `net8.0` target defines `NET8_0` and `NET8_0_OR_GREATER` but not `NET9_0_OR_GREATER`.   | List of strings | optional |  `[]`  |
| <a id="csharp_binary-editorconfig_files"></a>editorconfig_files |  `.editorconfig` and global analyzer config files passed to the compiler with `-analyzerconfig`, the same as MSBuild `EditorConfigFiles` items. Sections such as `[*.cs]` match source paths under the directory of the file, so keep a `.editorconfig` next to or above the sources it covers. Severity settings such as `dotnet_diagnostic.CS8618.severity = none` apply to compiler warnings and to the SDK's CA analyzers, which every target runs like dotnet build. Other analyzer rules take effect only when their package is in `plugins` or `deps`.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_binary-env"></a>env |  Environment variables for `bazel run` of a binary and `bazel test` of a test. Values expand `$(rlocationpath)` and the other location functions for labels in `data` and `deps`. Tests run in .NET globalization invariant mode (`DOTNET_SYSTEM_GLOBALIZATION_INVARIANT=1`) so they pass on hosts without ICU, unless `runtime_config_options` sets `System.Globalization.Invariant`. Set it to `0` here to test culture specific behavior with the host's ICU data.   | <a href="https://bazel.build/rules/lib/dict">Dictionary: String -> String</a> | optional |  `{}`  |
| <a id="csharp_binary-exports"></a>exports |  Dependencies exported to downstream consumers.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_binary-framework_references"></a>framework_references |  Shared frameworks this target uses, the same as MSBuild `FrameworkReference` items. The only supported value is `"Microsoft.AspNetCore.App"`, since `Microsoft.NETCore.App` is always referenced. A target gets the framework's reference assemblies at compile time, and everything that depends on it gets them too, so an executable lists the framework in its runtimeconfig.json and the runtime loads it. `sdk = "Microsoft.NET.Sdk.Web"` implies `"Microsoft.AspNetCore.App"`.   | List of strings | optional |  `[]`  |
| <a id="csharp_binary-generate_assembly_info"></a>generate_assembly_info |  Generate `AssemblyCompany`, `AssemblyConfiguration`, `AssemblyTitle`, `AssemblyProduct`, `AssemblyVersion`, `AssemblyFileVersion` and `AssemblyInformationalVersion` attributes, like MSBuild `GenerateAssemblyInfo`. Company, title and product are the assembly name, the configuration is `Release` under `-c opt` and `Debug` otherwise, and the three versions come from `version`. Set it to False to declare them in a source instead, for example one from a stamped genrule. A target that declares one of these attributes itself needs `generate_assembly_info = False`. The `TargetFramework` and `InternalsVisibleTo` attributes are generated either way.   | Boolean | optional |  `True`  |
| <a id="csharp_binary-generate_documentation_file"></a>generate_documentation_file |  Writes the `///` comments to `<assembly>.xml` next to the dll, the same as MSBuild `GenerateDocumentationFile`. IDEs read that file to show the docs for anyone who references the assembly. Like MSBuild, the compiler then warns with CS1591 for each public member that has no `///` comment, which fails the build under `warn_as_error` unless `nowarn` lists it.   | Boolean | optional |  `False`  |
| <a id="csharp_binary-implicit_usings"></a>implicit_usings |  Synthesize implicit global usings namespace imports.   | Boolean | optional |  `True`  |
| <a id="csharp_binary-internals_visible_to"></a>internals_visible_to |  Friend assembly names, the same as MSBuild `InternalsVisibleTo` items. Each friend compiles against a reference assembly that keeps internal members. Every other dependent compiles against a public reference assembly without them, so an internal edit only recompiles the friends.   | List of strings | optional |  `[]`  |
| <a id="csharp_binary-langversion"></a>langversion |  C# language version, the same as MSBuild `LangVersion`, such as `13`, `latest` or `preview`. Unset, it is the default C# version of the target framework like dotnet build, so `net8.0` compiles as C# 12 and `net10.0` as C# 14, whichever SDK compiles. See [C# language versioning](https://learn.microsoft.com/dotnet/csharp/language-reference/language-versioning).   | String | optional |  `""`  |
| <a id="csharp_binary-native_libs"></a>native_libs |  Shared libraries for `DllImport`, such as a `cc_shared_library`. They land next to the app's dll, with the shared libraries in their runfiles, for every app that depends on this target. A plain `cc_library` needs a `cc_shared_library` around it.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_binary-nowarn"></a>nowarn |  Compiler diagnostic codes to suppress.   | List of strings | optional |  `[]`  |
| <a id="csharp_binary-nullable"></a>nullable |  Nullable context, the same as MSBuild `Nullable`: `enable`, `disable`, `warnings` or `annotations`. The default `enable` matches the `dotnet new` templates. A project with no `<Nullable>` compiles with `disable`, so set `nullable = "disable"` for code that has not moved to nullable reference types.   | String | optional |  `"enable"`  |
| <a id="csharp_binary-output_assembly"></a>output_assembly |  Name of the compiled assembly, the same as MSBuild `AssemblyName`. Defaults to the target name, or its last part when the name has a slash. It names the dll, pdb and reference assembly, and for executables the runtimeconfig.json and deps.json, and it is the default prefix of embedded resource names. The executable Bazel runs keeps the target name. Two assemblies with the same name can't load into one app, so an executable fails analysis when two of its assemblies share a name and one of them is built from sources.   | String | optional |  `""`  |
| <a id="csharp_binary-plugins"></a>plugins |  Roslyn analyzer and generator plugins.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_binary-reference_aliases"></a>reference_aliases |  Extern aliases for targets in `deps`, the same as MSBuild `Aliases` on a `PackageReference` or `ProjectReference`. Each value is a comma separated list of alias names, and `global` keeps the reference in the global namespace too. For example `{"@nuget//:System.Collections.Immutable": "global,SCI"}` lets the sources write `extern alias SCI;`. The aliases apply to the target's own assemblies, not to those of its dependencies.   | <a href="https://bazel.build/rules/lib/dict">Dictionary: Label -> String</a> | optional |  `{}`  |
| <a id="csharp_binary-runtime_config_options"></a>runtime_config_options |  Properties for `configProperties` in the runtimeconfig.json, which also applies outside `bazel run`, like MSBuild `RuntimeHostConfigurationOption` items and properties such as `InvariantGlobalization`, `ServerGarbageCollection`, `ConcurrentGarbageCollection` and `TieredPGO`. For example `{"System.Globalization.Invariant": "true"}` runs without ICU, and named cultures such as `fr-FR` then also need `{"System.Globalization.PredefinedCulturesOnly": "false"}`. `"true"` and `"false"` in any case become booleans and integers become numbers.   | <a href="https://bazel.build/rules/lib/dict">Dictionary: String -> String</a> | optional |  `{}`  |
| <a id="csharp_binary-sdk"></a>sdk |  Project SDK the target follows, the same as the `Sdk` of an MSBuild project. `Microsoft.NET.Sdk.Web` adds the ASP.NET Core implicit usings, references `Microsoft.AspNetCore.App` and, for an executable, turns on server garbage collection (MSBuild `ServerGarbageCollection`) in its runtimeconfig.json, which `runtime_config_options` can override. Other executables use workstation garbage collection and the default roll forward, which stays on their own .NET major version, like dotnet build. `Microsoft.NET.Sdk.Worker` adds the Microsoft.Extensions hosting usings and, as in MSBuild, no reference, so the target also needs `framework_references = ["Microsoft.AspNetCore.App"]` or the Microsoft.Extensions.Hosting NuGet package.   | String | optional |  `"Microsoft.NET.Sdk"`  |
| <a id="csharp_binary-target_framework"></a>target_framework |  Target framework moniker, one of net8.0, net9.0, net10.0, net11.0. Picks the SDK, reference pack, and runtime the target builds and runs against, so its .NET version must be listed in `dotnet_versions` of `csharp.toolchain`. When unset, the target uses the framework of the target that depends on it, or the newest version in the root module's `dotnet_versions` when built directly. A library left unset that a dependent builds for a framework other than that default writes its outputs to `<name>_<framework>/`, like `bin/<framework>` in dotnet build, so one app can use it built for two frameworks. So a binary pinned to another framework, or `--//csharp/settings:target_framework`, moves the libraries it builds under `<name>_<framework>/`. An app that gets a library built for two frameworks compiles against, loads and stages the copy built for its own framework, else the first in dependency order. A dependency can't target a newer framework than the target that uses it.   | String | optional |  `""`  |
| <a id="csharp_binary-target_type"></a>target_type |  Compiler target type output flag.   | String | optional |  `"exe"`  |
| <a id="csharp_binary-usings"></a>usings |  Namespaces imported into every source file, the same as MSBuild `<Using Include="..." />` items. Only namespaces work here, not the `Alias` or `Static` forms of those items. They are written as `global using` directives next to the implicit usings, and also when `implicit_usings = False`.   | List of strings | optional |  `[]`  |
| <a id="csharp_binary-version"></a>version |  Version of the assembly, the same as MSBuild `Version`, for example `2.3.4` or `2.3.4-beta.1`. Like dotnet build, `AssemblyInformationalVersion` is this value, and `AssemblyVersion` and `AssemblyFileVersion` are its numeric part before `-` or `+` padded to four numbers, `2.3.4.0`. Used when `generate_assembly_info` is True.   | String | optional |  `"1.0.0"`  |
| <a id="csharp_binary-warn_as_error"></a>warn_as_error |  Treat compiler warnings as errors.   | Boolean | optional |  `False`  |
| <a id="csharp_binary-warning_level"></a>warning_level |  Compiler warning level, the same as MSBuild `WarningLevel`. The default `-1` uses the major version of the target framework like dotnet build, so `net10.0` compiles with `-warn:10` and reports the [warning waves](https://learn.microsoft.com/dotnet/csharp/language-reference/compiler-messages/warning-waves) up to .NET 10. Set `4` to report only the warnings from before warning waves. That drops only the newer CS warning waves. The SDK's CA rules still run, and each one is silenced with `dotnet_diagnostic.<id>.severity = none` in `editorconfig_files`.   | Integer | optional |  `-1`  |


<a id="csharp_import"></a>

## csharp_import

<pre>
load("@rules_csharp//csharp:defs.bzl", "csharp_import")

csharp_import(<a href="#csharp_import-name">name</a>, <a href="#csharp_import-deps">deps</a>, <a href="#csharp_import-analyzers">analyzers</a>, <a href="#csharp_import-compile_refs">compile_refs</a>, <a href="#csharp_import-dlls">dlls</a>, <a href="#csharp_import-exports">exports</a>, <a href="#csharp_import-interceptors_namespaces">interceptors_namespaces</a>,
              <a href="#csharp_import-native_libs">native_libs</a>, <a href="#csharp_import-nuget_package">nuget_package</a>, <a href="#csharp_import-plugins">plugins</a>, <a href="#csharp_import-runtime_dlls">runtime_dlls</a>, <a href="#csharp_import-satellites">satellites</a>, <a href="#csharp_import-target_framework">target_framework</a>,
              <a href="#csharp_import-test_runtime_dlls">test_runtime_dlls</a>)
</pre>

Imports precompiled reference and implementation assemblies.

**ATTRIBUTES**


| Name  | Description | Type | Mandatory | Default |
| :------------- | :------------- | :------------- | :------------- | :------------- |
| <a id="csharp_import-name"></a>name |  A unique name for this target.   | <a href="https://bazel.build/concepts/labels#target-names">Name</a> | required |  |
| <a id="csharp_import-deps"></a>deps |  Direct dependency libraries.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_import-analyzers"></a>analyzers |  Precompiled Roslyn analyzer DLL files.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_import-compile_refs"></a>compile_refs |  Precompiled reference assembly DLL files.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_import-dlls"></a>dlls |  Precompiled implementation assembly DLL files.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_import-exports"></a>exports |  Dependencies exported to downstream consumers.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_import-interceptors_namespaces"></a>interceptors_namespaces |  Namespaces to enable interceptors in for targets that compile against this import, merged into one `-features:InterceptorsNamespaces=` with those of other imports and `additional_compiler_options`. NuGet package repos set it from the InterceptorsNamespaces their MSBuild targets always add.   | List of strings | optional |  `[]`  |
| <a id="csharp_import-native_libs"></a>native_libs |  Unmanaged target platform shared libraries.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_import-nuget_package"></a>nuget_package |  The NuGet package this target comes from, as `<id>/<version>`. NuGet package repositories set it, so a compile can settle a file that the package and a targeting pack both ship from the pack's PackageOverrides.txt, like dotnet build.   | String | optional |  `""`  |
| <a id="csharp_import-plugins"></a>plugins |  Roslyn analyzer and generator plugins.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_import-runtime_dlls"></a>runtime_dlls |  Precompiled runtime implementation assembly DLL files.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_import-satellites"></a>satellites |  Satellite resource assemblies, each in a directory named after its culture such as `fr/Name.resources.dll`. An executable places them in that directory next to its assembly.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_import-target_framework"></a>target_framework |  Target framework moniker string.   | String | optional |  `""`  |
| <a id="csharp_import-test_runtime_dlls"></a>test_runtime_dlls |  DLL files that restore copies next to a test, such as VSTest adapters. A `csharp_test` with `target_type = "library"` stages them next to the test assembly.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |


<a id="csharp_library"></a>

## csharp_library

<pre>
load("@rules_csharp//csharp:defs.bzl", "csharp_library")

csharp_library(<a href="#csharp_library-name">name</a>, <a href="#csharp_library-deps">deps</a>, <a href="#csharp_library-srcs">srcs</a>, <a href="#csharp_library-data">data</a>, <a href="#csharp_library-resources">resources</a>, <a href="#csharp_library-additional_compiler_options">additional_compiler_options</a>, <a href="#csharp_library-additional_files">additional_files</a>,
               <a href="#csharp_library-allow_unsafe_blocks">allow_unsafe_blocks</a>, <a href="#csharp_library-analyzers">analyzers</a>, <a href="#csharp_library-compile_refs">compile_refs</a>, <a href="#csharp_library-content">content</a>, <a href="#csharp_library-copy_to_output">copy_to_output</a>, <a href="#csharp_library-defines">defines</a>, <a href="#csharp_library-dlls">dlls</a>,
               <a href="#csharp_library-editorconfig_files">editorconfig_files</a>, <a href="#csharp_library-exports">exports</a>, <a href="#csharp_library-framework_references">framework_references</a>, <a href="#csharp_library-generate_assembly_info">generate_assembly_info</a>,
               <a href="#csharp_library-generate_documentation_file">generate_documentation_file</a>, <a href="#csharp_library-implicit_usings">implicit_usings</a>, <a href="#csharp_library-internals_visible_to">internals_visible_to</a>, <a href="#csharp_library-langversion">langversion</a>,
               <a href="#csharp_library-native_libs">native_libs</a>, <a href="#csharp_library-nowarn">nowarn</a>, <a href="#csharp_library-nullable">nullable</a>, <a href="#csharp_library-output_assembly">output_assembly</a>, <a href="#csharp_library-plugins">plugins</a>, <a href="#csharp_library-reference_aliases">reference_aliases</a>,
               <a href="#csharp_library-runtime_dlls">runtime_dlls</a>, <a href="#csharp_library-sdk">sdk</a>, <a href="#csharp_library-target_framework">target_framework</a>, <a href="#csharp_library-target_type">target_type</a>, <a href="#csharp_library-usings">usings</a>, <a href="#csharp_library-version">version</a>, <a href="#csharp_library-warn_as_error">warn_as_error</a>,
               <a href="#csharp_library-warning_level">warning_level</a>)
</pre>

Compiles C# source files into reference and implementation assemblies.

**ATTRIBUTES**


| Name  | Description | Type | Mandatory | Default |
| :------------- | :------------- | :------------- | :------------- | :------------- |
| <a id="csharp_library-name"></a>name |  A unique name for this target.   | <a href="https://bazel.build/concepts/labels#target-names">Name</a> | required |  |
| <a id="csharp_library-deps"></a>deps |  Direct dependency libraries.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_library-srcs"></a>srcs |  Source files to compile: C# (`.cs`), Razor components (`.razor`) and Razor pages and views (`.cshtml`). Razor files compile with the SDK's Razor source generator, the same as `sdk = "Microsoft.NET.Sdk.Web"` in dotnet build, under the namespace of `output_assembly` and their path in the package. Like dotnet build, a web `csharp_binary` or `csharp_test` names each library it depends on that has `.cshtml` files as an MVC application part, so `MapRazorPages` serves its pages. Scoped CSS and static web assets are not built.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_library-data"></a>data |  Files and targets needed at run time. Their files and runfiles join the runfiles of this target and of every executable that depends on it, along with the `content` of libraries it depends on.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_library-resources"></a>resources |  Files to embed in the assembly, the same as MSBuild `EmbeddedResource`, each mapped to its manifest resource name. An empty name defaults to `<output_assembly>.<file name>`. A `.resx` file is compiled to `.resources` first and its default name ends in `.resources`, so `new ResourceManager("<output_assembly>.Strings", assembly)` reads `Strings.resx`. Like dotnet build, a culture specific file such as `Strings.fr.resx` goes into the satellite assembly `fr/<output_assembly>.resources.dll` instead, named `<output_assembly>.Strings.fr.resources` by default, so that ResourceManager returns its strings for the `fr` culture. A name whose part before `.resx` is not a culture, such as `Strings.dev.resx`, stays in the main assembly. Only string entries are supported in `.resx` files, and an entry with a `type` or `mimetype` fails the build.   | <a href="https://bazel.build/rules/lib/dict">Dictionary: Label -> String</a> | optional |  `{}`  |
| <a id="csharp_library-additional_compiler_options"></a>additional_compiler_options |  Extra `csc` tokens appended after the rule's own flags, the same as MSBuild `AdditionalOptions`. Each entry is one token such as `-checked+` or `-highentropyva-`. `$(location)` of a file in `additional_files` expands to its path, as in `-keyfile:$(location key.snk)`. Prefer the dedicated attributes (`defines`, `nowarn`, `langversion`, `warning_level`, `warn_as_error`) when they cover the flag. Empty entries and response files that start with `@` fail analysis.   | List of strings | optional |  `[]`  |
| <a id="csharp_library-additional_files"></a>additional_files |  Files that analyzers and source generators read, such as `BannedSymbols.txt`, `PublicAPI.Shipped.txt` or `stylecop.json`, passed to the compiler with `-additionalfile`, the same as MSBuild `AdditionalFiles` items. They are inputs of the compile, so an edit recompiles and a sandbox or remote executor sees them. This target only. Dependents don't get them.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_library-allow_unsafe_blocks"></a>allow_unsafe_blocks |  Allows `unsafe` code, the same as MSBuild `AllowUnsafeBlocks`. Without it the compiler rejects any `unsafe` block or member with CS0227.   | Boolean | optional |  `False`  |
| <a id="csharp_library-analyzers"></a>analyzers |  Precompiled Roslyn analyzer DLL files.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_library-compile_refs"></a>compile_refs |  Precompiled reference assembly DLL files.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_library-content"></a>content |  Static files placed in the app directory of every `csharp_binary` and `csharp_test` that depends on this library, at their path relative to their package, so `cfg/app.json` lands at `cfg/app.json`. Same as MSBuild `Content` items with `CopyToOutputDirectory` in a referenced project. Use `copy_to_output` to pick another path.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_library-copy_to_output"></a>copy_to_output |  Files mapped to paths in the app directory, the same as MSBuild items with `CopyToOutputDirectory` and a `Link` path. An empty path keeps the file name. On a library they land in the app directory of every `csharp_binary` and `csharp_test` that depends on it.   | <a href="https://bazel.build/rules/lib/dict">Dictionary: Label -> String</a> | optional |  `{}`  |
| <a id="csharp_library-defines"></a>defines |  Preprocessor symbols to define during compilation, the same as MSBuild `DefineConstants`. Every compilation mode except `-c opt` also defines `DEBUG` and `TRACE`, like the MSBuild Debug configuration. `-c opt` defines `TRACE` and `RELEASE` and turns on optimizations, like the Release configuration. Like dotnet build, every target also gets the symbols of its target framework: `NET`, `NETCOREAPP`, `NET<major>_0`, `NET5_0_OR_GREATER` up to `NET<major>_0_OR_GREATER`, and `NETCOREAPP1_0_OR_GREATER` up to `NETCOREAPP3_1_OR_GREATER`. So a `net8.0` target defines `NET8_0` and `NET8_0_OR_GREATER` but not `NET9_0_OR_GREATER`.   | List of strings | optional |  `[]`  |
| <a id="csharp_library-dlls"></a>dlls |  Precompiled implementation assembly DLL files.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_library-editorconfig_files"></a>editorconfig_files |  `.editorconfig` and global analyzer config files passed to the compiler with `-analyzerconfig`, the same as MSBuild `EditorConfigFiles` items. Sections such as `[*.cs]` match source paths under the directory of the file, so keep a `.editorconfig` next to or above the sources it covers. Severity settings such as `dotnet_diagnostic.CS8618.severity = none` apply to compiler warnings and to the SDK's CA analyzers, which every target runs like dotnet build. Other analyzer rules take effect only when their package is in `plugins` or `deps`.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_library-exports"></a>exports |  Dependencies exported to downstream consumers.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_library-framework_references"></a>framework_references |  Shared frameworks this target uses, the same as MSBuild `FrameworkReference` items. The only supported value is `"Microsoft.AspNetCore.App"`, since `Microsoft.NETCore.App` is always referenced. A target gets the framework's reference assemblies at compile time, and everything that depends on it gets them too, so an executable lists the framework in its runtimeconfig.json and the runtime loads it. `sdk = "Microsoft.NET.Sdk.Web"` implies `"Microsoft.AspNetCore.App"`.   | List of strings | optional |  `[]`  |
| <a id="csharp_library-generate_assembly_info"></a>generate_assembly_info |  Generate `AssemblyCompany`, `AssemblyConfiguration`, `AssemblyTitle`, `AssemblyProduct`, `AssemblyVersion`, `AssemblyFileVersion` and `AssemblyInformationalVersion` attributes, like MSBuild `GenerateAssemblyInfo`. Company, title and product are the assembly name, the configuration is `Release` under `-c opt` and `Debug` otherwise, and the three versions come from `version`. Set it to False to declare them in a source instead, for example one from a stamped genrule. A target that declares one of these attributes itself needs `generate_assembly_info = False`. The `TargetFramework` and `InternalsVisibleTo` attributes are generated either way.   | Boolean | optional |  `True`  |
| <a id="csharp_library-generate_documentation_file"></a>generate_documentation_file |  Writes the `///` comments to `<assembly>.xml` next to the dll, the same as MSBuild `GenerateDocumentationFile`. IDEs read that file to show the docs for anyone who references the assembly. Like MSBuild, the compiler then warns with CS1591 for each public member that has no `///` comment, which fails the build under `warn_as_error` unless `nowarn` lists it.   | Boolean | optional |  `False`  |
| <a id="csharp_library-implicit_usings"></a>implicit_usings |  Synthesize implicit global usings namespace imports.   | Boolean | optional |  `True`  |
| <a id="csharp_library-internals_visible_to"></a>internals_visible_to |  Friend assembly names, the same as MSBuild `InternalsVisibleTo` items. Each friend compiles against a reference assembly that keeps internal members. Every other dependent compiles against a public reference assembly without them, so an internal edit only recompiles the friends.   | List of strings | optional |  `[]`  |
| <a id="csharp_library-langversion"></a>langversion |  C# language version, the same as MSBuild `LangVersion`, such as `13`, `latest` or `preview`. Unset, it is the default C# version of the target framework like dotnet build, so `net8.0` compiles as C# 12 and `net10.0` as C# 14, whichever SDK compiles. See [C# language versioning](https://learn.microsoft.com/dotnet/csharp/language-reference/language-versioning).   | String | optional |  `""`  |
| <a id="csharp_library-native_libs"></a>native_libs |  Shared libraries for `DllImport`, such as a `cc_shared_library`. They land next to the app's dll, with the shared libraries in their runfiles, for every app that depends on this target. A plain `cc_library` needs a `cc_shared_library` around it.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_library-nowarn"></a>nowarn |  Compiler diagnostic codes to suppress, the same as MSBuild `NoWarn`. CS1701 and CS1702 are always suppressed like in MSBuild, so a target on a newer framework than its dependencies builds quietly.   | List of strings | optional |  `[]`  |
| <a id="csharp_library-nullable"></a>nullable |  Nullable context, the same as MSBuild `Nullable`: `enable`, `disable`, `warnings` or `annotations`. The default `enable` matches the `dotnet new` templates. A project with no `<Nullable>` compiles with `disable`, so set `nullable = "disable"` for code that has not moved to nullable reference types.   | String | optional |  `"enable"`  |
| <a id="csharp_library-output_assembly"></a>output_assembly |  Name of the compiled assembly, the same as MSBuild `AssemblyName`. Defaults to the target name, or its last part when the name has a slash. It names the dll, pdb and reference assembly, and for executables the runtimeconfig.json and deps.json, and it is the default prefix of embedded resource names. The executable Bazel runs keeps the target name. Two assemblies with the same name can't load into one app, so an executable fails analysis when two of its assemblies share a name and one of them is built from sources.   | String | optional |  `""`  |
| <a id="csharp_library-plugins"></a>plugins |  Roslyn analyzer and generator plugins.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_library-reference_aliases"></a>reference_aliases |  Extern aliases for targets in `deps`, the same as MSBuild `Aliases` on a `PackageReference` or `ProjectReference`. Each value is a comma separated list of alias names, and `global` keeps the reference in the global namespace too. For example `{"@nuget//:System.Collections.Immutable": "global,SCI"}` lets the sources write `extern alias SCI;`. The aliases apply to the target's own assemblies, not to those of its dependencies.   | <a href="https://bazel.build/rules/lib/dict">Dictionary: Label -> String</a> | optional |  `{}`  |
| <a id="csharp_library-runtime_dlls"></a>runtime_dlls |  Precompiled runtime implementation assembly DLL files.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_library-sdk"></a>sdk |  Project SDK the target follows, the same as the `Sdk` of an MSBuild project. `Microsoft.NET.Sdk.Web` adds the ASP.NET Core implicit usings, references `Microsoft.AspNetCore.App` and, for an executable, turns on server garbage collection (MSBuild `ServerGarbageCollection`) in its runtimeconfig.json, which `runtime_config_options` can override. Other executables use workstation garbage collection and the default roll forward, which stays on their own .NET major version, like dotnet build. `Microsoft.NET.Sdk.Worker` adds the Microsoft.Extensions hosting usings and, as in MSBuild, no reference, so the target also needs `framework_references = ["Microsoft.AspNetCore.App"]` or the Microsoft.Extensions.Hosting NuGet package.   | String | optional |  `"Microsoft.NET.Sdk"`  |
| <a id="csharp_library-target_framework"></a>target_framework |  Target framework moniker, one of net8.0, net9.0, net10.0, net11.0. Picks the SDK, reference pack, and runtime the target builds and runs against, so its .NET version must be listed in `dotnet_versions` of `csharp.toolchain`. When unset, the target uses the framework of the target that depends on it, or the newest version in the root module's `dotnet_versions` when built directly. A library left unset that a dependent builds for a framework other than that default writes its outputs to `<name>_<framework>/`, like `bin/<framework>` in dotnet build, so one app can use it built for two frameworks. So a binary pinned to another framework, or `--//csharp/settings:target_framework`, moves the libraries it builds under `<name>_<framework>/`. An app that gets a library built for two frameworks compiles against, loads and stages the copy built for its own framework, else the first in dependency order. A dependency can't target a newer framework than the target that uses it.   | String | optional |  `""`  |
| <a id="csharp_library-target_type"></a>target_type |  Compiler target type output flag.   | String | optional |  `"library"`  |
| <a id="csharp_library-usings"></a>usings |  Namespaces imported into every source file, the same as MSBuild `<Using Include="..." />` items. Only namespaces work here, not the `Alias` or `Static` forms of those items. They are written as `global using` directives next to the implicit usings, and also when `implicit_usings = False`.   | List of strings | optional |  `[]`  |
| <a id="csharp_library-version"></a>version |  Version of the assembly, the same as MSBuild `Version`, for example `2.3.4` or `2.3.4-beta.1`. Like dotnet build, `AssemblyInformationalVersion` is this value, and `AssemblyVersion` and `AssemblyFileVersion` are its numeric part before `-` or `+` padded to four numbers, `2.3.4.0`. Used when `generate_assembly_info` is True.   | String | optional |  `"1.0.0"`  |
| <a id="csharp_library-warn_as_error"></a>warn_as_error |  Treat compiler warnings as errors, the same as MSBuild `TreatWarningsAsErrors`. Warnings that `nowarn` suppresses, and CS1701 and CS1702, never fail the build.   | Boolean | optional |  `False`  |
| <a id="csharp_library-warning_level"></a>warning_level |  Compiler warning level, the same as MSBuild `WarningLevel`. The default `-1` uses the major version of the target framework like dotnet build, so `net10.0` compiles with `-warn:10` and reports the [warning waves](https://learn.microsoft.com/dotnet/csharp/language-reference/compiler-messages/warning-waves) up to .NET 10. Set `4` to report only the warnings from before warning waves. That drops only the newer CS warning waves. The SDK's CA rules still run, and each one is silenced with `dotnet_diagnostic.<id>.severity = none` in `editorconfig_files`.   | Integer | optional |  `-1`  |


<a id="csharp_test"></a>

## csharp_test

<pre>
load("@rules_csharp//csharp:defs.bzl", "csharp_test")

csharp_test(<a href="#csharp_test-name">name</a>, <a href="#csharp_test-deps">deps</a>, <a href="#csharp_test-srcs">srcs</a>, <a href="#csharp_test-data">data</a>, <a href="#csharp_test-resources">resources</a>, <a href="#csharp_test-additional_compiler_options">additional_compiler_options</a>, <a href="#csharp_test-additional_files">additional_files</a>,
            <a href="#csharp_test-allow_unsafe_blocks">allow_unsafe_blocks</a>, <a href="#csharp_test-content">content</a>, <a href="#csharp_test-copy_to_output">copy_to_output</a>, <a href="#csharp_test-defines">defines</a>, <a href="#csharp_test-editorconfig_files">editorconfig_files</a>, <a href="#csharp_test-env">env</a>,
            <a href="#csharp_test-env_inherit">env_inherit</a>, <a href="#csharp_test-exports">exports</a>, <a href="#csharp_test-framework_references">framework_references</a>, <a href="#csharp_test-generate_assembly_info">generate_assembly_info</a>,
            <a href="#csharp_test-generate_documentation_file">generate_documentation_file</a>, <a href="#csharp_test-implicit_usings">implicit_usings</a>, <a href="#csharp_test-internals_visible_to">internals_visible_to</a>, <a href="#csharp_test-langversion">langversion</a>,
            <a href="#csharp_test-native_libs">native_libs</a>, <a href="#csharp_test-nowarn">nowarn</a>, <a href="#csharp_test-nullable">nullable</a>, <a href="#csharp_test-output_assembly">output_assembly</a>, <a href="#csharp_test-plugins">plugins</a>, <a href="#csharp_test-reference_aliases">reference_aliases</a>,
            <a href="#csharp_test-runtime_config_options">runtime_config_options</a>, <a href="#csharp_test-sdk">sdk</a>, <a href="#csharp_test-target_framework">target_framework</a>, <a href="#csharp_test-target_type">target_type</a>, <a href="#csharp_test-test_filter">test_filter</a>, <a href="#csharp_test-usings">usings</a>, <a href="#csharp_test-version">version</a>,
            <a href="#csharp_test-warn_as_error">warn_as_error</a>, <a href="#csharp_test-warning_level">warning_level</a>)
</pre>

Compiles and executes a C# test binary under the Bazel test harness.

A test runs in one of two ways, picked by `target_type`:

- `"exe"` (the default) builds a program and runs its `Main`. A nonzero exit code fails the test.
  The program owns everything else: it gets `test_filter` in `TESTBRIDGE_TEST_ONLY`, and with
  `shard_count` it reads `TEST_TOTAL_SHARDS` and `TEST_SHARD_INDEX` and must touch
  `TEST_SHARD_STATUS_FILE`. It may write JUnit XML to `XML_OUTPUT_FILE`.
- `"library"` builds a test assembly and runs it under VSTest, the runner behind `dotnet test`.
  Depend on `Microsoft.NET.Test.Sdk` and a test framework with its adapter from NuGet, such as
  `MSTest.TestFramework` with `MSTest.TestAdapter` or `xunit` with `xunit.runner.visualstudio`.
  The rule finds the adapter, fails when no test runs, splits the test cases across `shard_count`
  shards, and writes one `<testcase>` per test to `test.xml`.

`bazel coverage` reports line, branch, and method coverage of instrumented C# sources, collected with
[Coverlet](https://github.com/coverlet-coverage/coverlet) and merged by Bazel into LCOV. That's the code a
test depends on, in both modes. Add `--instrument_test_targets` to count the test's own sources too. NuGet
packages and the test frameworks are never instrumented, so their pdbs don't slow coverage down. CI
checks coverage on Linux, macOS and Windows. On Windows it needs Bazel 9 or later, since older Bazel can't start its
coverage wrapper there.

**ATTRIBUTES**


| Name  | Description | Type | Mandatory | Default |
| :------------- | :------------- | :------------- | :------------- | :------------- |
| <a id="csharp_test-name"></a>name |  A unique name for this target.   | <a href="https://bazel.build/concepts/labels#target-names">Name</a> | required |  |
| <a id="csharp_test-deps"></a>deps |  Direct dependency libraries.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_test-srcs"></a>srcs |  Source files to compile: C# (`.cs`), Razor components (`.razor`) and Razor pages and views (`.cshtml`). Razor files compile with the SDK's Razor source generator, the same as `sdk = "Microsoft.NET.Sdk.Web"` in dotnet build, under the namespace of `output_assembly` and their path in the package. Like dotnet build, a web `csharp_binary` or `csharp_test` names each library it depends on that has `.cshtml` files as an MVC application part, so `MapRazorPages` serves its pages. Scoped CSS and static web assets are not built.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_test-data"></a>data |  Files and targets needed at run time. Their files and runfiles join the runfiles of this target and of every executable that depends on it, along with the `content` of libraries it depends on.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_test-resources"></a>resources |  Files to embed in the assembly, the same as MSBuild `EmbeddedResource`, each mapped to its manifest resource name. An empty name defaults to `<output_assembly>.<file name>`. A `.resx` file is compiled to `.resources` first and its default name ends in `.resources`, so `new ResourceManager("<output_assembly>.Strings", assembly)` reads `Strings.resx`. Like dotnet build, a culture specific file such as `Strings.fr.resx` goes into the satellite assembly `fr/<output_assembly>.resources.dll` instead, named `<output_assembly>.Strings.fr.resources` by default, so that ResourceManager returns its strings for the `fr` culture. A name whose part before `.resx` is not a culture, such as `Strings.dev.resx`, stays in the main assembly. Only string entries are supported in `.resx` files, and an entry with a `type` or `mimetype` fails the build.   | <a href="https://bazel.build/rules/lib/dict">Dictionary: Label -> String</a> | optional |  `{}`  |
| <a id="csharp_test-additional_compiler_options"></a>additional_compiler_options |  Extra `csc` tokens appended after the rule's own flags, the same as MSBuild `AdditionalOptions`. Each entry is one token such as `-checked+` or `-highentropyva-`. `$(location)` of a file in `additional_files` expands to its path, as in `-keyfile:$(location key.snk)`. Prefer the dedicated attributes (`defines`, `nowarn`, `langversion`, `warning_level`, `warn_as_error`) when they cover the flag. Empty entries and response files that start with `@` fail analysis.   | List of strings | optional |  `[]`  |
| <a id="csharp_test-additional_files"></a>additional_files |  Files that analyzers and source generators read, such as `BannedSymbols.txt`, `PublicAPI.Shipped.txt` or `stylecop.json`, passed to the compiler with `-additionalfile`, the same as MSBuild `AdditionalFiles` items. They are inputs of the compile, so an edit recompiles and a sandbox or remote executor sees them. This target only. Dependents don't get them.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_test-allow_unsafe_blocks"></a>allow_unsafe_blocks |  Allows `unsafe` code, the same as MSBuild `AllowUnsafeBlocks`. Without it the compiler rejects any `unsafe` block or member with CS0227.   | Boolean | optional |  `False`  |
| <a id="csharp_test-content"></a>content |  Static files placed next to the assembly at their path relative to their package, so `wwwroot/css/app.css` lands at `wwwroot/css/app.css`. Same as MSBuild `Content` items with `CopyToOutputDirectory`. The `content` of libraries this target depends on lands the same way, and this target's own file wins when both use one path. Two libraries with different files at one path fail at analysis. Use `copy_to_output` to pick another path.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_test-copy_to_output"></a>copy_to_output |  Files mapped to paths in the app directory, the same as MSBuild items with `CopyToOutputDirectory` and a `Link` path. An empty path keeps the file name. On a library they land in the app directory of every `csharp_binary` and `csharp_test` that depends on it.   | <a href="https://bazel.build/rules/lib/dict">Dictionary: Label -> String</a> | optional |  `{}`  |
| <a id="csharp_test-defines"></a>defines |  Preprocessor symbols to define during compilation, the same as MSBuild `DefineConstants`. Every compilation mode except `-c opt` also defines `DEBUG` and `TRACE`, like the MSBuild Debug configuration. `-c opt` defines `TRACE` and `RELEASE` and turns on optimizations, like the Release configuration. Like dotnet build, every target also gets the symbols of its target framework: `NET`, `NETCOREAPP`, `NET<major>_0`, `NET5_0_OR_GREATER` up to `NET<major>_0_OR_GREATER`, and `NETCOREAPP1_0_OR_GREATER` up to `NETCOREAPP3_1_OR_GREATER`. So a `net8.0` target defines `NET8_0` and `NET8_0_OR_GREATER` but not `NET9_0_OR_GREATER`.   | List of strings | optional |  `[]`  |
| <a id="csharp_test-editorconfig_files"></a>editorconfig_files |  `.editorconfig` and global analyzer config files passed to the compiler with `-analyzerconfig`, the same as MSBuild `EditorConfigFiles` items. Sections such as `[*.cs]` match source paths under the directory of the file, so keep a `.editorconfig` next to or above the sources it covers. Severity settings such as `dotnet_diagnostic.CS8618.severity = none` apply to compiler warnings and to the SDK's CA analyzers, which every target runs like dotnet build. Other analyzer rules take effect only when their package is in `plugins` or `deps`.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_test-env"></a>env |  Environment variables for `bazel run` of a binary and `bazel test` of a test. Values expand `$(rlocationpath)` and the other location functions for labels in `data` and `deps`. Tests run in .NET globalization invariant mode (`DOTNET_SYSTEM_GLOBALIZATION_INVARIANT=1`) so they pass on hosts without ICU, unless `runtime_config_options` sets `System.Globalization.Invariant`. Set it to `0` here to test culture specific behavior with the host's ICU data.   | <a href="https://bazel.build/rules/lib/dict">Dictionary: String -> String</a> | optional |  `{}`  |
| <a id="csharp_test-env_inherit"></a>env_inherit |  Environment variables inherited from client environment.   | List of strings | optional |  `[]`  |
| <a id="csharp_test-exports"></a>exports |  Dependencies exported to downstream consumers.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_test-framework_references"></a>framework_references |  Shared frameworks this target uses, the same as MSBuild `FrameworkReference` items. The only supported value is `"Microsoft.AspNetCore.App"`, since `Microsoft.NETCore.App` is always referenced. A target gets the framework's reference assemblies at compile time, and everything that depends on it gets them too, so an executable lists the framework in its runtimeconfig.json and the runtime loads it. `sdk = "Microsoft.NET.Sdk.Web"` implies `"Microsoft.AspNetCore.App"`.   | List of strings | optional |  `[]`  |
| <a id="csharp_test-generate_assembly_info"></a>generate_assembly_info |  Generate `AssemblyCompany`, `AssemblyConfiguration`, `AssemblyTitle`, `AssemblyProduct`, `AssemblyVersion`, `AssemblyFileVersion` and `AssemblyInformationalVersion` attributes, like MSBuild `GenerateAssemblyInfo`. Company, title and product are the assembly name, the configuration is `Release` under `-c opt` and `Debug` otherwise, and the three versions come from `version`. Set it to False to declare them in a source instead, for example one from a stamped genrule. A target that declares one of these attributes itself needs `generate_assembly_info = False`. The `TargetFramework` and `InternalsVisibleTo` attributes are generated either way.   | Boolean | optional |  `True`  |
| <a id="csharp_test-generate_documentation_file"></a>generate_documentation_file |  Writes the `///` comments to `<assembly>.xml` next to the dll, the same as MSBuild `GenerateDocumentationFile`. IDEs read that file to show the docs for anyone who references the assembly. Like MSBuild, the compiler then warns with CS1591 for each public member that has no `///` comment, which fails the build under `warn_as_error` unless `nowarn` lists it.   | Boolean | optional |  `False`  |
| <a id="csharp_test-implicit_usings"></a>implicit_usings |  Synthesize implicit global usings namespace imports.   | Boolean | optional |  `True`  |
| <a id="csharp_test-internals_visible_to"></a>internals_visible_to |  Friend assembly names, the same as MSBuild `InternalsVisibleTo` items. Each friend compiles against a reference assembly that keeps internal members. Every other dependent compiles against a public reference assembly without them, so an internal edit only recompiles the friends.   | List of strings | optional |  `[]`  |
| <a id="csharp_test-langversion"></a>langversion |  C# language version, the same as MSBuild `LangVersion`, such as `13`, `latest` or `preview`. Unset, it is the default C# version of the target framework like dotnet build, so `net8.0` compiles as C# 12 and `net10.0` as C# 14, whichever SDK compiles. See [C# language versioning](https://learn.microsoft.com/dotnet/csharp/language-reference/language-versioning).   | String | optional |  `""`  |
| <a id="csharp_test-native_libs"></a>native_libs |  Shared libraries for `DllImport`, such as a `cc_shared_library`. They land next to the app's dll, with the shared libraries in their runfiles, for every app that depends on this target. A plain `cc_library` needs a `cc_shared_library` around it.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_test-nowarn"></a>nowarn |  Compiler diagnostic codes to suppress.   | List of strings | optional |  `[]`  |
| <a id="csharp_test-nullable"></a>nullable |  Nullable context, the same as MSBuild `Nullable`: `enable`, `disable`, `warnings` or `annotations`. The default `enable` matches the `dotnet new` templates. A project with no `<Nullable>` compiles with `disable`, so set `nullable = "disable"` for code that has not moved to nullable reference types.   | String | optional |  `"enable"`  |
| <a id="csharp_test-output_assembly"></a>output_assembly |  Name of the compiled assembly, the same as MSBuild `AssemblyName`. Defaults to the target name, or its last part when the name has a slash. It names the dll, pdb and reference assembly, and for executables the runtimeconfig.json and deps.json, and it is the default prefix of embedded resource names. The executable Bazel runs keeps the target name. Two assemblies with the same name can't load into one app, so an executable fails analysis when two of its assemblies share a name and one of them is built from sources.   | String | optional |  `""`  |
| <a id="csharp_test-plugins"></a>plugins |  Roslyn analyzer and generator plugins.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_test-reference_aliases"></a>reference_aliases |  Extern aliases for targets in `deps`, the same as MSBuild `Aliases` on a `PackageReference` or `ProjectReference`. Each value is a comma separated list of alias names, and `global` keeps the reference in the global namespace too. For example `{"@nuget//:System.Collections.Immutable": "global,SCI"}` lets the sources write `extern alias SCI;`. The aliases apply to the target's own assemblies, not to those of its dependencies.   | <a href="https://bazel.build/rules/lib/dict">Dictionary: Label -> String</a> | optional |  `{}`  |
| <a id="csharp_test-runtime_config_options"></a>runtime_config_options |  Properties for `configProperties` in the runtimeconfig.json, which also applies outside `bazel run`, like MSBuild `RuntimeHostConfigurationOption` items and properties such as `InvariantGlobalization`, `ServerGarbageCollection`, `ConcurrentGarbageCollection` and `TieredPGO`. For example `{"System.Globalization.Invariant": "true"}` runs without ICU, and named cultures such as `fr-FR` then also need `{"System.Globalization.PredefinedCulturesOnly": "false"}`. `"true"` and `"false"` in any case become booleans and integers become numbers.   | <a href="https://bazel.build/rules/lib/dict">Dictionary: String -> String</a> | optional |  `{}`  |
| <a id="csharp_test-sdk"></a>sdk |  Project SDK the target follows, the same as the `Sdk` of an MSBuild project. `Microsoft.NET.Sdk.Web` adds the ASP.NET Core implicit usings, references `Microsoft.AspNetCore.App` and, for an executable, turns on server garbage collection (MSBuild `ServerGarbageCollection`) in its runtimeconfig.json, which `runtime_config_options` can override. Other executables use workstation garbage collection and the default roll forward, which stays on their own .NET major version, like dotnet build. `Microsoft.NET.Sdk.Worker` adds the Microsoft.Extensions hosting usings and, as in MSBuild, no reference, so the target also needs `framework_references = ["Microsoft.AspNetCore.App"]` or the Microsoft.Extensions.Hosting NuGet package.   | String | optional |  `"Microsoft.NET.Sdk"`  |
| <a id="csharp_test-target_framework"></a>target_framework |  Target framework moniker, one of net8.0, net9.0, net10.0, net11.0. Picks the SDK, reference pack, and runtime the target builds and runs against, so its .NET version must be listed in `dotnet_versions` of `csharp.toolchain`. When unset, the target uses the framework of the target that depends on it, or the newest version in the root module's `dotnet_versions` when built directly. A library left unset that a dependent builds for a framework other than that default writes its outputs to `<name>_<framework>/`, like `bin/<framework>` in dotnet build, so one app can use it built for two frameworks. So a binary pinned to another framework, or `--//csharp/settings:target_framework`, moves the libraries it builds under `<name>_<framework>/`. An app that gets a library built for two frameworks compiles against, loads and stages the copy built for its own framework, else the first in dependency order. A dependency can't target a newer framework than the target that uses it.   | String | optional |  `""`  |
| <a id="csharp_test-target_type"></a>target_type |  `"exe"` runs the program's `Main` as the test. `"library"` runs the assembly's tests under VSTest.   | String | optional |  `"exe"`  |
| <a id="csharp_test-test_filter"></a>test_filter |  Default test filter, overridden by `--test_filter`. In library mode it is a VSTest [filter](https://learn.microsoft.com/dotnet/core/testing/selective-unit-tests), such as `TestCategory=Fast` or `FullyQualifiedName~Parser`.   | String | optional |  `""`  |
| <a id="csharp_test-usings"></a>usings |  Namespaces imported into every source file, the same as MSBuild `<Using Include="..." />` items. Only namespaces work here, not the `Alias` or `Static` forms of those items. They are written as `global using` directives next to the implicit usings, and also when `implicit_usings = False`.   | List of strings | optional |  `[]`  |
| <a id="csharp_test-version"></a>version |  Version of the assembly, the same as MSBuild `Version`, for example `2.3.4` or `2.3.4-beta.1`. Like dotnet build, `AssemblyInformationalVersion` is this value, and `AssemblyVersion` and `AssemblyFileVersion` are its numeric part before `-` or `+` padded to four numbers, `2.3.4.0`. Used when `generate_assembly_info` is True.   | String | optional |  `"1.0.0"`  |
| <a id="csharp_test-warn_as_error"></a>warn_as_error |  Treat compiler warnings as errors.   | Boolean | optional |  `False`  |
| <a id="csharp_test-warning_level"></a>warning_level |  Compiler warning level, the same as MSBuild `WarningLevel`. The default `-1` uses the major version of the target framework like dotnet build, so `net10.0` compiles with `-warn:10` and reports the [warning waves](https://learn.microsoft.com/dotnet/csharp/language-reference/compiler-messages/warning-waves) up to .NET 10. Set `4` to report only the warnings from before warning waves. That drops only the newer CS warning waves. The SDK's CA rules still run, and each one is silenced with `dotnet_diagnostic.<id>.severity = none` in `editorconfig_files`.   | Integer | optional |  `-1`  |


<a id="CSharpAnalyzerInfo"></a>

## CSharpAnalyzerInfo

<pre>
load("@rules_csharp//csharp:defs.bzl", "CSharpAnalyzerInfo")

CSharpAnalyzerInfo(*, <a href="#CSharpAnalyzerInfo-analyzers">analyzers</a>, <a href="#CSharpAnalyzerInfo-nuget_packages">nuget_packages</a>)
</pre>

Propagates Roslyn analyzer and source generator assembly files.

**FIELDS**

| Name  | Description | Default Value |
| :------------- | :------------- | :------------- |
| <a id="CSharpAnalyzerInfo-analyzers"></a>analyzers | Depset of Roslyn analyzer and generator assembly Files, plus the AnalysisLevel `.globalconfig` Files of the Microsoft.CodeAnalysis.NetAnalyzers package. | `None` |
| <a id="CSharpAnalyzerInfo-nuget_packages"></a>nuget_packages | Depset of structs with the `file`, NuGet `id` and `version` of each analyzer that a NuGet package ships. | `None` |


<a id="CSharpInfo"></a>

## CSharpInfo

<pre>
load("@rules_csharp//csharp:defs.bzl", "CSharpInfo")

CSharpInfo(*, <a href="#CSharpInfo-compile_ref">compile_ref</a>, <a href="#CSharpInfo-compile_refs">compile_refs</a>, <a href="#CSharpInfo-runtime_dll">runtime_dll</a>, <a href="#CSharpInfo-transitive_compile_refs">transitive_compile_refs</a>,
           <a href="#CSharpInfo-transitive_runtime_dlls">transitive_runtime_dlls</a>, <a href="#CSharpInfo-transitive_native_libs">transitive_native_libs</a>, <a href="#CSharpInfo-target_framework">target_framework</a>, <a href="#CSharpInfo-compilation">compilation</a>, <a href="#CSharpInfo-pdb">pdb</a>,
           <a href="#CSharpInfo-xml_doc">xml_doc</a>, <a href="#CSharpInfo-friend_refs">friend_refs</a>, <a href="#CSharpInfo-framework_references">framework_references</a>, <a href="#CSharpInfo-nuget_packages">nuget_packages</a>, <a href="#CSharpInfo-interceptors_namespaces">interceptors_namespaces</a>,
           <a href="#CSharpInfo-transitive_assemblies">transitive_assemblies</a>, <a href="#CSharpInfo-transitive_content">transitive_content</a>, <a href="#CSharpInfo-transitive_pdbs">transitive_pdbs</a>, <a href="#CSharpInfo-transitive_satellites">transitive_satellites</a>,
           <a href="#CSharpInfo-transitive_test_runtime_dlls">transitive_test_runtime_dlls</a>)
</pre>

Propagates compilation references, runtime assemblies, and unmanaged libraries.

**FIELDS**

| Name  | Description | Default Value |
| :------------- | :------------- | :------------- |
| <a id="CSharpInfo-compile_ref"></a>compile_ref | Metadata-only reference assembly File produced by -refout. | `None` |
| <a id="CSharpInfo-compile_refs"></a>compile_refs | Tuple of this target's own reference assembly Files, without those of its dependencies. Defaults to `compile_ref`. A library with `internals_visible_to` lists its public reference assembly. `reference_aliases` of a dependent applies to these. | `None` |
| <a id="CSharpInfo-runtime_dll"></a>runtime_dll | Implementation assembly File. | `None` |
| <a id="CSharpInfo-transitive_compile_refs"></a>transitive_compile_refs | Depset of reference assembly Files for compilation. | `None` |
| <a id="CSharpInfo-transitive_runtime_dlls"></a>transitive_runtime_dlls | Depset of runtime assembly Files for execution. | `None` |
| <a id="CSharpInfo-transitive_native_libs"></a>transitive_native_libs | Depset of target platform unmanaged shared libraries. | `None` |
| <a id="CSharpInfo-target_framework"></a>target_framework | Target framework moniker string (for example net8.0). | `""` |
| <a id="CSharpInfo-compilation"></a>compilation | Struct of what csharp_common.compile compiled: `sources` and `generated_sources` C# Files, the generated assembly info among them, the `.razor` and `.cshtml` `razor_sources` Files with their paths in the owner's package as `razor_target_paths`, the `references` Files passed to the compiler, friends' internal ones included, `reference_aliases` mapping those of them with `reference_aliases` to their comma separated aliases, the `resources` as structs of `file` and `logical_name`, `output_type` (`Exe` or `Library`), `output_assembly`, `sdk`, `defines`, `langversion`, `nullable`, `implicit_usings`, `usings`, `allow_unsafe_blocks`, `generate_assembly_info`, `version`, `warning_level`, `warn_as_error`, `nowarn`, `framework_references`, the `analyzers` Files of plugins and deps and the `runtime_config_options` of a binary or test, or None for a target not compiled from sources. | `None` |
| <a id="CSharpInfo-pdb"></a>pdb | Portable program database symbol File. | `None` |
| <a id="CSharpInfo-xml_doc"></a>xml_doc | XML documentation File written with `generate_documentation_file`, or None. | `None` |
| <a id="CSharpInfo-friend_refs"></a>friend_refs | Depset of structs with `public` and `internal` reference assembly Files and the `friends` assembly names of each library with `internals_visible_to`. A friend compiles against `internal`, every other dependent against `public`. | `None` |
| <a id="CSharpInfo-framework_references"></a>framework_references | Depset of shared framework names (for example Microsoft.AspNetCore.App) this target and its dependencies need at compile time and run time. | `None` |
| <a id="CSharpInfo-nuget_packages"></a>nuget_packages | Depset of structs with the `file`, NuGet `id` and `version` of each compile reference that a NuGet package ships, from this target and its dependencies. | `None` |
| <a id="CSharpInfo-interceptors_namespaces"></a>interceptors_namespaces | Depset of namespace strings that NuGet packages among the direct dependencies, and the imports they pull in, enable interceptors in, the way their MSBuild targets add to InterceptorsNamespaces. Compiling dependents pass them to csc. | `None` |
| <a id="CSharpInfo-transitive_assemblies"></a>transitive_assemblies | Preorder depset of structs with the `target_framework`, `runtime_dll`, `pdb`, `compile_refs` and `application_part` (True when it compiled `.cshtml` files) of each library built from source here and in its dependencies, so a dependent keeps one copy of a library built for two frameworks. | `None` |
| <a id="CSharpInfo-transitive_content"></a>transitive_content | Depset of structs with a `path` in the app directory, the `file` that lands there and the `dll` of the library built from sources that brought it, else None, from the `content` and `copy_to_output` of this target and its dependencies. | `None` |
| <a id="CSharpInfo-transitive_pdbs"></a>transitive_pdbs | Depset of the pdb Files of this target and the assemblies it depends on that were built from sources. | `None` |
| <a id="CSharpInfo-transitive_satellites"></a>transitive_satellites | Depset of satellite resource assembly Files, each in a directory named after its culture, such as `fr/Name.resources.dll`. | `None` |
| <a id="CSharpInfo-transitive_test_runtime_dlls"></a>transitive_test_runtime_dlls | Depset of Files that a library csharp_test stages next to the test assembly, such as VSTest adapters. | `None` |


<a id="CSharpToolchainInfo"></a>

## CSharpToolchainInfo

<pre>
load("@rules_csharp//csharp:defs.bzl", "CSharpToolchainInfo")

CSharpToolchainInfo(*, <a href="#CSharpToolchainInfo-aspnetcore_ref_pack">aspnetcore_ref_pack</a>, <a href="#CSharpToolchainInfo-aspnetcore_ref_pack_analyzers">aspnetcore_ref_pack_analyzers</a>, <a href="#CSharpToolchainInfo-csc_dll">csc_dll</a>, <a href="#CSharpToolchainInfo-csc_worker">csc_worker</a>,
                    <a href="#CSharpToolchainInfo-csc_worker_files">csc_worker_files</a>, <a href="#CSharpToolchainInfo-dotnet_env">dotnet_env</a>, <a href="#CSharpToolchainInfo-dotnet_muxer">dotnet_muxer</a>, <a href="#CSharpToolchainInfo-dotnet_runtime_files">dotnet_runtime_files</a>, <a href="#CSharpToolchainInfo-host_model">host_model</a>,
                    <a href="#CSharpToolchainInfo-host_pack">host_pack</a>, <a href="#CSharpToolchainInfo-host_rid">host_rid</a>, <a href="#CSharpToolchainInfo-analysis_level_configs">analysis_level_configs</a>, <a href="#CSharpToolchainInfo-net_analyzers">net_analyzers</a>, <a href="#CSharpToolchainInfo-package_overrides">package_overrides</a>,
                    <a href="#CSharpToolchainInfo-razor_generator">razor_generator</a>, <a href="#CSharpToolchainInfo-ref_pack">ref_pack</a>, <a href="#CSharpToolchainInfo-ref_pack_analyzers">ref_pack_analyzers</a>, <a href="#CSharpToolchainInfo-runtime_muxer">runtime_muxer</a>, <a href="#CSharpToolchainInfo-runtime_pack">runtime_pack</a>,
                    <a href="#CSharpToolchainInfo-sdk_files">sdk_files</a>, <a href="#CSharpToolchainInfo-sdk_version">sdk_version</a>, <a href="#CSharpToolchainInfo-supports_path_mapping">supports_path_mapping</a>, <a href="#CSharpToolchainInfo-target_framework">target_framework</a>, <a href="#CSharpToolchainInfo-target_rid">target_rid</a>)
</pre>

Defines resolved C# SDK tools, packs, and target monikers.

**FIELDS**

| Name  | Description | Default Value |
| :------------- | :------------- | :------------- |
| <a id="CSharpToolchainInfo-aspnetcore_ref_pack"></a>aspnetcore_ref_pack | Depset of reference assembly Files for Microsoft.AspNetCore.App. | `None` |
| <a id="CSharpToolchainInfo-aspnetcore_ref_pack_analyzers"></a>aspnetcore_ref_pack_analyzers | Depset of source generator and analyzer Files from the Microsoft.AspNetCore.App targeting pack. | `None` |
| <a id="CSharpToolchainInfo-csc_dll"></a>csc_dll | Host File for Roslyn compiler assembly. | `None` |
| <a id="CSharpToolchainInfo-csc_worker"></a>csc_worker | CscWorker.dll File, which dotnet_muxer runs as the persistent compile worker. | `None` |
| <a id="CSharpToolchainInfo-csc_worker_files"></a>csc_worker_files | Depset of the dotnet runtime and compiler files that compiles run with, CscWorker included. | `None` |
| <a id="CSharpToolchainInfo-dotnet_env"></a>dotnet_env | Dictionary of sealed environment variables for hermetic dotnet execution. | `None` |
| <a id="CSharpToolchainInfo-dotnet_muxer"></a>dotnet_muxer | Host executable File for dotnet driver. | `None` |
| <a id="CSharpToolchainInfo-dotnet_runtime_files"></a>dotnet_runtime_files | Depset of the dotnet driver and the runtime files it needs to run an app. | `None` |
| <a id="CSharpToolchainInfo-host_model"></a>host_model | Host File for the newest SDK's Microsoft.NET.HostModel.dll. | `None` |
| <a id="CSharpToolchainInfo-host_pack"></a>host_pack | Binary template File for target platform application host. | `None` |
| <a id="CSharpToolchainInfo-host_rid"></a>host_rid | Host runtime identifier string. | `None` |
| <a id="CSharpToolchainInfo-analysis_level_configs"></a>analysis_level_configs | Dictionary from file name to the SDK's analysislevel_<N>_default.globalconfig Files. | `None` |
| <a id="CSharpToolchainInfo-net_analyzers"></a>net_analyzers | Depset of the SDK's CA analyzer Files that compiles pass by default, like dotnet build. | `None` |
| <a id="CSharpToolchainInfo-package_overrides"></a>package_overrides | Struct with the `netcore` and `aspnetcore` dicts of the packages each targeting pack replaces, by lowercased NuGet id, to the newest version it replaces, from its data/PackageOverrides.txt. | `None` |
| <a id="CSharpToolchainInfo-razor_generator"></a>razor_generator | Depset of the SDK's Razor source generator Files that compiles pass when srcs include .razor or .cshtml files. | `None` |
| <a id="CSharpToolchainInfo-ref_pack"></a>ref_pack | Depset of reference assembly Files for target framework. | `None` |
| <a id="CSharpToolchainInfo-ref_pack_analyzers"></a>ref_pack_analyzers | Depset of source generator and analyzer Files from the target framework's targeting pack. | `None` |
| <a id="CSharpToolchainInfo-runtime_muxer"></a>runtime_muxer | The target platform's dotnet File, which the app's runtime directory carries. | `None` |
| <a id="CSharpToolchainInfo-runtime_pack"></a>runtime_pack | Depset of runtime assembly Files for target platform. | `None` |
| <a id="CSharpToolchainInfo-sdk_files"></a>sdk_files | Depset of every file of the host .NET SDK, for running the dotnet CLI itself. | `None` |
| <a id="CSharpToolchainInfo-sdk_version"></a>sdk_version | Version string of the SDK that razor_generator comes from, such as 11.0.101. | `None` |
| <a id="CSharpToolchainInfo-supports_path_mapping"></a>supports_path_mapping | Whether compiles let Bazel map their paths under --experimental_output_paths=strip. | `False` |
| <a id="CSharpToolchainInfo-target_framework"></a>target_framework | Target framework moniker string. | `None` |
| <a id="CSharpToolchainInfo-target_rid"></a>target_rid | Target runtime identifier string. | `None` |


<a id="csharp_common.compile"></a>

## csharp_common.compile

<pre>
load("@rules_csharp//csharp:defs.bzl", "csharp_common")

csharp_common.compile(<a href="#csharp_common.compile-ctx">ctx</a>, <a href="#csharp_common.compile-srcs">srcs</a>, <a href="#csharp_common.compile-deps">deps</a>, <a href="#csharp_common.compile-exports">exports</a>, <a href="#csharp_common.compile-target_framework">target_framework</a>, <a href="#csharp_common.compile-is_analyzer">is_analyzer</a>)
</pre>

Compiles C# sources into an assembly, the same way csharp_library does.

The rule calling this needs `toolchains = csharp_common.toolchains` and the attributes in
`csharp_common.attrs`. These attributes change the compile when the rule has one of that name,
so give an unrelated attribute another name: `additional_compiler_options`, `additional_files`,
`allow_unsafe_blocks`, `content`, `copy_to_output`, `data`, `defines`, `editorconfig_files`,
`framework_references`, `generate_assembly_info`, `generate_documentation_file`, `implicit_usings`,
`internals_visible_to`, `langversion`, `native_libs`, `nowarn`, `nullable`, `output_assembly`, `plugins`, `resources`,
`sdk`, `target_type`, `usings`, `version`, `warn_as_error` and `warning_level`. They take the values and meaning of
the csharp_library attributes of the same name. Coverage instruments the files of the rule's own
`srcs` attribute, so sources made in the rule are not instrumented.


**PARAMETERS**


| Name  | Description | Default Value |
| :------------- | :------------- | :------------- |
| <a id="csharp_common.compile-ctx"></a>ctx |  rule context.   |  none |
| <a id="csharp_common.compile-srcs"></a>srcs |  list of .cs Files, or directories of them.   |  none |
| <a id="csharp_common.compile-deps"></a>deps |  list of targets with CSharpInfo or CSharpAnalyzerInfo to compile against.   |  `[]` |
| <a id="csharp_common.compile-exports"></a>exports |  list of targets with CSharpInfo whose references pass on to dependents.   |  `[]` |
| <a id="csharp_common.compile-target_framework"></a>target_framework |  target framework moniker. Empty uses the toolchain's.   |  `""` |
| <a id="csharp_common.compile-is_analyzer"></a>is_analyzer |  compiles a Roslyn analyzer or source generator. The result also has a CSharpAnalyzerInfo with the assembly, so it works in `plugins`.   |  `False` |

**RETURNS**

A list of providers for the rule to return. The first is the CSharpInfo and the second the DefaultInfo.


