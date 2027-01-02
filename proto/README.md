<!-- Generated with Stardoc: http://skydoc.bazel.build -->

Protobuf and gRPC rules for rules_csharp.

These rules live in the `rules_csharp_proto` module so the core `rules_csharp` module carries no
protobuf dependency. Add both modules to `MODULE.bazel`:

```starlark
bazel_dep(name = "rules_csharp", version = "0.13.0")
bazel_dep(name = "rules_csharp_proto", version = "0.13.0")
```

Then load the rules from this file:

```starlark
load("@rules_csharp_proto//csharp:defs.bzl", "csharp_grpc_library", "csharp_proto_library")
```

Each `csharp_proto_library` compiles the `.proto` files of one `proto_library`. When `order.proto`
imports `money.proto` from another `proto_library`, give that one its own `csharp_proto_library`
and put it in `deps` or `exports`, directly or through a `csharp_library` that exports it.
Protos whose C# ships in a NuGet package other than `Google.Protobuf` need their own
`csharp_proto_library` too. The generated code also needs the `Google.Protobuf` package, which has
the well-known types such as `google.protobuf.Timestamp`:

```starlark
csharp_proto_library(
    name = "money_cs_proto",
    proto = ":money_proto",
    deps = ["@nuget//:Google.Protobuf"],
)

csharp_proto_library(
    name = "order_cs_proto",
    proto = ":order_proto",  # imports money.proto and google/protobuf/timestamp.proto
    deps = [
        ":money_cs_proto",
        "@nuget//:Google.Protobuf",
    ],
)
```

The rules run protoc from protobuf's proto toolchain. By default that's protoc built from source,
which needs a C++17 compiler. To use the prebuilt protoc that protobuf publishes, add this to
`.bazelrc`:

```
common --@protobuf//bazel/toolchains:prefer_prebuilt_protoc
```

protobuf publishes no Windows Arm64 protoc, so there the rules run the x64 one with or without that
flag.

On Bazel 7 and 8 also add `common --incompatible_enable_proto_toolchain_resolution`, or
`proto_library` keeps building protoc from source. Bazel 7's default C++ toolchain can't build it.
Under `--incompatible_auto_exec_groups`, every `proto_library` fails analysis while proto
toolchain resolution is on, the default since Bazel 9. protobuf's protoc authenticity check runs
an action without passing its toolchain. The fix, https://github.com/protocolbuffers/protobuf/pull/28328,
isn't in a stable protobuf release yet. Until it is, add
`common --noincompatible_enable_proto_toolchain_resolution` next to `--incompatible_auto_exec_groups`.
`proto_library` then builds protoc from source.

`csharp_grpc_library` runs `grpc_csharp_plugin` from the `Grpc.Tools` NuGet package, which Bazel
downloads from nuget.org when a build first needs it. The `grpc` extension's `tools` tag sets where
it comes from, with the same attributes and meaning as on `csharp.toolchain`:

```starlark
grpc = use_extension("@rules_csharp_proto//csharp:extensions.bzl", "grpc")
grpc.tools(
    mirror_urls = ["https://artifacts.example.com/nuget"],
    use_public_sources = False,
)
```

| Attribute | Description |
| :--- | :--- |
| `mirror_urls` | Mirror base URLs, tried in order. Each serves `grpc.tools.<version>.nupkg` at its root or as a NuGet flat container, `grpc.tools/<version>/grpc.tools.<version>.nupkg`. |
| `use_public_sources` | Whether to fall back to nuget.org after the mirrors. Defaults to `True`. When `False`, Bazel never contacts nuget.org for it, and with no mirror the build fails and says how to provide the plugin. Once any tag turns it off, other tags can't turn it back on. |
| `netrc` | Authentication netrc configuration file label. Without it, `$NETRC` or the user's `.netrc` is read. |
| `auth_patterns` | Host to authentication pattern mappings. |

For an offline build, set these on `grpc.tools` too. Grpc.Tools takes its own `mirror_urls`,
`use_public_sources` and `netrc` here, so turning public sources off on `csharp.toolchain` and
`nuget` alone doesn't keep Bazel off nuget.org for it.

The root module's tags win over those of its dependencies. A build that registers its own
`proto_lang_toolchain` for `@rules_csharp_proto//csharp/toolchains:grpc_toolchain_type`, for example
with the plugin from its own NuGet hub, never downloads it.

<a id="csharp_grpc_library"></a>

## csharp_grpc_library

<pre>
load("@rules_csharp_proto//csharp:defs.bzl", "csharp_grpc_library")

csharp_grpc_library(<a href="#csharp_grpc_library-name">name</a>, <a href="#csharp_grpc_library-deps">deps</a>, <a href="#csharp_grpc_library-srcs">srcs</a>, <a href="#csharp_grpc_library-data">data</a>, <a href="#csharp_grpc_library-resources">resources</a>, <a href="#csharp_grpc_library-additional_compiler_options">additional_compiler_options</a>,
                    <a href="#csharp_grpc_library-additional_files">additional_files</a>, <a href="#csharp_grpc_library-allow_unsafe_blocks">allow_unsafe_blocks</a>, <a href="#csharp_grpc_library-analyzers">analyzers</a>, <a href="#csharp_grpc_library-compile_refs">compile_refs</a>, <a href="#csharp_grpc_library-content">content</a>,
                    <a href="#csharp_grpc_library-copy_to_output">copy_to_output</a>, <a href="#csharp_grpc_library-defines">defines</a>, <a href="#csharp_grpc_library-dlls">dlls</a>, <a href="#csharp_grpc_library-editorconfig_files">editorconfig_files</a>, <a href="#csharp_grpc_library-enable_aot_analyzer">enable_aot_analyzer</a>,
                    <a href="#csharp_grpc_library-enable_configuration_binding_generator">enable_configuration_binding_generator</a>, <a href="#csharp_grpc_library-enable_request_delegate_generator">enable_request_delegate_generator</a>,
                    <a href="#csharp_grpc_library-enable_single_file_analyzer">enable_single_file_analyzer</a>, <a href="#csharp_grpc_library-enable_trim_analyzer">enable_trim_analyzer</a>, <a href="#csharp_grpc_library-enforce_code_style_in_build">enforce_code_style_in_build</a>,
                    <a href="#csharp_grpc_library-exports">exports</a>, <a href="#csharp_grpc_library-framework_references">framework_references</a>, <a href="#csharp_grpc_library-generate_assembly_info">generate_assembly_info</a>,
                    <a href="#csharp_grpc_library-generate_documentation_file">generate_documentation_file</a>, <a href="#csharp_grpc_library-implicit_usings">implicit_usings</a>, <a href="#csharp_grpc_library-internals_visible_to">internals_visible_to</a>, <a href="#csharp_grpc_library-langversion">langversion</a>,
                    <a href="#csharp_grpc_library-native_libs">native_libs</a>, <a href="#csharp_grpc_library-nowarn">nowarn</a>, <a href="#csharp_grpc_library-nullable">nullable</a>, <a href="#csharp_grpc_library-output_assembly">output_assembly</a>, <a href="#csharp_grpc_library-plugin">plugin</a>, <a href="#csharp_grpc_library-plugins">plugins</a>, <a href="#csharp_grpc_library-proto">proto</a>,
                    <a href="#csharp_grpc_library-publish_trimmed">publish_trimmed</a>, <a href="#csharp_grpc_library-reference_aliases">reference_aliases</a>, <a href="#csharp_grpc_library-runtime_dlls">runtime_dlls</a>, <a href="#csharp_grpc_library-sdk">sdk</a>, <a href="#csharp_grpc_library-target_framework">target_framework</a>,
                    <a href="#csharp_grpc_library-target_type">target_type</a>, <a href="#csharp_grpc_library-usings">usings</a>, <a href="#csharp_grpc_library-version">version</a>, <a href="#csharp_grpc_library-warn_as_error">warn_as_error</a>, <a href="#csharp_grpc_library-warning_level">warning_level</a>)
</pre>

Compiles Protocol Buffer and gRPC service definitions into a C# assembly library.

For each `service` it generates the client class and the service base class, the same code
`Grpc.Tools` generates for `<Protobuf GrpcServices="Both">`. That code needs the `Grpc.Core.Api`
package as well as `Google.Protobuf`:

```starlark
csharp_grpc_library(
    name = "echo_cs_grpc",
    proto = ":echo_proto",
    deps = [
        "@nuget//:Google.Protobuf",
        "@nuget//:Grpc.Core.Api",
    ],
)
```

A server or client app adds a transport such as `Grpc.AspNetCore` or `Grpc.Net.Client` to its own
deps.

**ATTRIBUTES**


| Name  | Description | Type | Mandatory | Default |
| :------------- | :------------- | :------------- | :------------- | :------------- |
| <a id="csharp_grpc_library-name"></a>name |  A unique name for this target.   | <a href="https://bazel.build/concepts/labels#target-names">Name</a> | required |  |
| <a id="csharp_grpc_library-deps"></a>deps |  Direct dependency libraries.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_grpc_library-srcs"></a>srcs |  C# source files to compile.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_grpc_library-data"></a>data |  Files and targets needed at run time. Their files and runfiles join the runfiles of this target and of every executable that depends on it, along with the `content` of libraries it depends on.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_grpc_library-resources"></a>resources |  Files to embed in the assembly, the same as MSBuild `EmbeddedResource`, each mapped to its manifest resource name. An empty name defaults to `<output_assembly>.<file name>`. A `.resx` file is compiled to `.resources` first and its default name ends in `.resources`, so `new ResourceManager("<output_assembly>.Strings", assembly)` reads `Strings.resx`. Like dotnet build, a culture specific file such as `Strings.fr.resx` goes into the satellite assembly `fr/<output_assembly>.resources.dll` instead, named `<output_assembly>.Strings.fr.resources` by default, so that ResourceManager returns its strings for the `fr` culture. A name whose part before `.resx` is not a culture, such as `Strings.dev.resx`, stays in the main assembly. Only string entries are supported in `.resx` files, and an entry with a `type` or `mimetype` fails the build.   | <a href="https://bazel.build/rules/lib/dict">Dictionary: Label -> String</a> | optional |  `{}`  |
| <a id="csharp_grpc_library-additional_compiler_options"></a>additional_compiler_options |  Extra `csc` tokens appended after the rule's own flags, the same as MSBuild `AdditionalOptions`. Each entry is one token such as `-checked+` or `-highentropyva-`. `$(location)` of a file in `additional_files` expands to its path, as in `-keyfile:$(location key.snk)`. Prefer the dedicated attributes (`defines`, `nowarn`, `langversion`, `warning_level`, `warn_as_error`) when they cover the flag. Empty entries and response files that start with `@` fail analysis.   | List of strings | optional |  `[]`  |
| <a id="csharp_grpc_library-additional_files"></a>additional_files |  Files that analyzers and source generators read, such as `BannedSymbols.txt`, `PublicAPI.Shipped.txt` or `stylecop.json`, passed to the compiler with `-additionalfile`, the same as MSBuild `AdditionalFiles` items. They are inputs of the compile, so an edit recompiles and a sandbox or remote executor sees them. This target only. Dependents don't get them.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_grpc_library-allow_unsafe_blocks"></a>allow_unsafe_blocks |  Allows `unsafe` code, the same as MSBuild `AllowUnsafeBlocks`. Without it the compiler rejects any `unsafe` block or member with CS0227.   | Boolean | optional |  `False`  |
| <a id="csharp_grpc_library-analyzers"></a>analyzers |  Precompiled Roslyn analyzer DLL files.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_grpc_library-compile_refs"></a>compile_refs |  Precompiled reference assembly DLL files.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_grpc_library-content"></a>content |  Static files placed in the app directory of every `csharp_binary` and `csharp_test` that depends on this library, at their path relative to their package, so `cfg/app.json` lands at `cfg/app.json`. Same as MSBuild `Content` items with `CopyToOutputDirectory` in a referenced project. Use `copy_to_output` to pick another path.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_grpc_library-copy_to_output"></a>copy_to_output |  Files mapped to paths in the app directory, the same as MSBuild items with `CopyToOutputDirectory` and a `Link` path. An empty path keeps the file name. On a library they land in the app directory of every `csharp_binary` and `csharp_test` that depends on it.   | <a href="https://bazel.build/rules/lib/dict">Dictionary: Label -> String</a> | optional |  `{}`  |
| <a id="csharp_grpc_library-defines"></a>defines |  Preprocessor symbols to define during compilation, the same as MSBuild `DefineConstants`. Every compilation mode except `-c opt` also defines `DEBUG` and `TRACE`, like the MSBuild Debug configuration. `-c opt` defines `TRACE` and `RELEASE` and turns on optimizations, like the Release configuration. Like dotnet build, every target also gets the symbols of its target framework: `NET`, `NETCOREAPP`, `NET<major>_0`, `NET5_0_OR_GREATER` up to `NET<major>_0_OR_GREATER`, and `NETCOREAPP1_0_OR_GREATER` up to `NETCOREAPP3_1_OR_GREATER`. So a `net8.0` target defines `NET8_0` and `NET8_0_OR_GREATER` but not `NET9_0_OR_GREATER`.   | List of strings | optional |  `[]`  |
| <a id="csharp_grpc_library-dlls"></a>dlls |  Precompiled implementation assembly DLL files.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_grpc_library-editorconfig_files"></a>editorconfig_files |  `.editorconfig` and global analyzer config files passed to the compiler with `-analyzerconfig`, the same as MSBuild `EditorConfigFiles` items. Sections such as `[*.cs]` match source paths under the directory of the file, so keep a `.editorconfig` next to or above the sources it covers. Severity settings such as `dotnet_diagnostic.CS8618.severity = none` apply to compiler warnings and to the SDK's CA analyzers, which every target runs like dotnet build. Other analyzer rules take effect only when their package is in `plugins` or `deps`.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_grpc_library-enable_aot_analyzer"></a>enable_aot_analyzer |  Reports code that native AOT can't compile, with the analyzers of the toolchain's Microsoft.NET.ILLink.Tasks pack, the same as MSBuild `EnableAotAnalyzer`. The SDK turns it on for `PublishAot` and `IsAotCompatible`, and `sync --from-csproj` sets it from the project.   | Boolean | optional |  `False`  |
| <a id="csharp_grpc_library-enable_configuration_binding_generator"></a>enable_configuration_binding_generator |  Runs the configuration binding generator of the ASP.NET Core targeting pack, which writes the `Bind` and `Get` calls on configuration at compile time, the same as MSBuild `EnableConfigurationBindingGenerator`. The SDK turns it on for apps with `PublishTrimmed` or `PublishAot`, and `sync --from-csproj` sets it from the project.   | Boolean | optional |  `False`  |
| <a id="csharp_grpc_library-enable_request_delegate_generator"></a>enable_request_delegate_generator |  Runs the request delegate generator of the ASP.NET Core targeting pack, which writes the minimal API endpoints at compile time, the same as MSBuild `EnableRequestDelegateGenerator`. The SDK turns it on for apps with `PublishTrimmed` or `PublishAot`, and `sync --from-csproj` sets it from the project.   | Boolean | optional |  `False`  |
| <a id="csharp_grpc_library-enable_single_file_analyzer"></a>enable_single_file_analyzer |  Reports code that breaks in a single-file app, with the analyzers of the toolchain's Microsoft.NET.ILLink.Tasks pack, the same as MSBuild `EnableSingleFileAnalyzer`. The SDK turns it on for `PublishSingleFile`, `PublishAot` and `IsAotCompatible`, and `sync --from-csproj` sets it from the project.   | Boolean | optional |  `False`  |
| <a id="csharp_grpc_library-enable_trim_analyzer"></a>enable_trim_analyzer |  Reports code that trimming can break, with the analyzers of the toolchain's Microsoft.NET.ILLink.Tasks pack, the same as MSBuild `EnableTrimAnalyzer`. The SDK turns it on for `PublishTrimmed`, `PublishAot` and `IsTrimmable`, and `sync --from-csproj` sets it from the project.   | Boolean | optional |  `False`  |
| <a id="csharp_grpc_library-enforce_code_style_in_build"></a>enforce_code_style_in_build |  Runs the toolchain SDK's C# code style analyzers during the build, the same as MSBuild `EnforceCodeStyleInBuild`. Set the severity of each rule in `editorconfig_files`. `sync --from-csproj` sets it from the project.   | Boolean | optional |  `False`  |
| <a id="csharp_grpc_library-exports"></a>exports |  Dependencies exported to downstream consumers.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_grpc_library-framework_references"></a>framework_references |  Shared frameworks this target uses, the same as MSBuild `FrameworkReference` items. The only supported value is `"Microsoft.AspNetCore.App"`, since `Microsoft.NETCore.App` is always referenced. A target gets the framework's reference assemblies at compile time, and everything that depends on it gets them too, so an executable lists the framework in its runtimeconfig.json and the runtime loads it. `sdk = "Microsoft.NET.Sdk.Web"` implies `"Microsoft.AspNetCore.App"`.   | List of strings | optional |  `[]`  |
| <a id="csharp_grpc_library-generate_assembly_info"></a>generate_assembly_info |  Generate `AssemblyCompany`, `AssemblyConfiguration`, `AssemblyTitle`, `AssemblyProduct`, `AssemblyVersion`, `AssemblyFileVersion` and `AssemblyInformationalVersion` attributes, like MSBuild `GenerateAssemblyInfo`. Company, title and product are the assembly name, the configuration is `Release` under `-c opt` and `Debug` otherwise, and the three versions come from `version`. Set it to False to declare them in a source instead, for example one from a stamped genrule. A target that declares one of these attributes itself needs `generate_assembly_info = False`. The `TargetFramework` and `InternalsVisibleTo` attributes are generated either way.   | Boolean | optional |  `True`  |
| <a id="csharp_grpc_library-generate_documentation_file"></a>generate_documentation_file |  Writes the `///` comments to `<assembly>.xml` next to the dll, the same as MSBuild `GenerateDocumentationFile`. IDEs read that file to show the docs for anyone who references the assembly. Like MSBuild, the compiler then warns with CS1591 for each public member that has no `///` comment, which fails the build under `warn_as_error` unless `nowarn` lists it.   | Boolean | optional |  `False`  |
| <a id="csharp_grpc_library-implicit_usings"></a>implicit_usings |  Synthesize implicit global usings namespace imports.   | Boolean | optional |  `True`  |
| <a id="csharp_grpc_library-internals_visible_to"></a>internals_visible_to |  Friend assembly names, the same as MSBuild `InternalsVisibleTo` items. Each friend compiles against a reference assembly that keeps internal members. Every other dependent compiles against a public reference assembly without them, so an internal edit only recompiles the friends.   | List of strings | optional |  `[]`  |
| <a id="csharp_grpc_library-langversion"></a>langversion |  C# language version, the same as MSBuild `LangVersion`, such as `13`, `latest` or `preview`. Unset, it is the default C# version of the target framework like dotnet build, so `net8.0` compiles as C# 12 and `net10.0` as C# 14, whichever SDK compiles. See [C# language versioning](https://learn.microsoft.com/dotnet/csharp/language-reference/language-versioning).   | String | optional |  `""`  |
| <a id="csharp_grpc_library-native_libs"></a>native_libs |  Shared libraries for `DllImport`, such as a `cc_shared_library`. They land next to the app's dll, with the shared libraries in their runfiles, for every app that depends on this target. A plain `cc_library` needs a `cc_shared_library` around it.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_grpc_library-nowarn"></a>nowarn |  Compiler diagnostic codes to suppress, the same as MSBuild `NoWarn`. CS1701 and CS1702 are always suppressed like in MSBuild, so a target on a newer framework than its dependencies builds quietly.   | List of strings | optional |  `[]`  |
| <a id="csharp_grpc_library-nullable"></a>nullable |  Nullable context, the same as MSBuild `Nullable`: `enable`, `disable`, `warnings` or `annotations`. The default `enable` matches the `dotnet new` templates. A project with no `<Nullable>` compiles with `disable`, so set `nullable = "disable"` for code that has not moved to nullable reference types.   | String | optional |  `"enable"`  |
| <a id="csharp_grpc_library-output_assembly"></a>output_assembly |  Name of the compiled assembly, the same as MSBuild `AssemblyName`. Defaults to the target name, or its last part when the name has a slash. It names the dll, pdb and reference assembly, and for executables the runtimeconfig.json and deps.json, and it is the default prefix of embedded resource names. The executable Bazel runs keeps the target name. Two assemblies with the same name can't load into one app, so an executable fails analysis when two of its assemblies share a name and one of them is built from sources.   | String | optional |  `""`  |
| <a id="csharp_grpc_library-plugin"></a>plugin |  A protoc plugin that writes the gRPC client and service code, instead of the one from the `@rules_csharp_proto//csharp/toolchains:grpc_toolchain_type` toolchain. That toolchain's default is `grpc_csharp_plugin` from the `Grpc.Tools` 2.85.0 NuGet package, picked for the exec platform (Linux x64, arm64 and x86, macOS, Windows x64, x86 and Arm64). Register another `proto_lang_toolchain` for that type, or set this, to use another build of the plugin, for example one built from source with the `grpc` module.   | <a href="https://bazel.build/concepts/labels">Label</a> | optional |  `None`  |
| <a id="csharp_grpc_library-plugins"></a>plugins |  Roslyn analyzer and generator plugins.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_grpc_library-proto"></a>proto |  The `proto_library` whose `.proto` files this target compiles to C#. Protos it imports from other `proto_library` targets aren't compiled here. Put a `csharp_proto_library` for each of those in `deps` or `exports`, the same as a `ProjectReference` to the project that compiles them, directly or through a `csharp_library` that exports it. Analysis fails and names the missing protos otherwise. The well-known types such as `google/protobuf/timestamp.proto` come from the `Google.Protobuf` package.   | <a href="https://bazel.build/concepts/labels">Label</a> | required |  |
| <a id="csharp_grpc_library-publish_trimmed"></a>publish_trimmed |  Compiles the target as part of a trimmed app, the same as MSBuild `PublishTrimmed`, which `PublishAot` turns on too. Like dotnet build, its compiles pass the analyzers of the toolchain's Microsoft.NET.ILLink.Tasks pack, with trim analysis off unless `enable_trim_analyzer` turns it on. `sync --from-csproj` sets both from the project.   | Boolean | optional |  `False`  |
| <a id="csharp_grpc_library-reference_aliases"></a>reference_aliases |  Extern aliases for targets in `deps`, the same as MSBuild `Aliases` on a `PackageReference` or `ProjectReference`. Each value is a comma separated list of alias names, and `global` keeps the reference in the global namespace too. For example `{"@nuget//:System.Collections.Immutable": "global,SCI"}` lets the sources write `extern alias SCI;`. The aliases apply to the target's own assemblies, not to those of its dependencies.   | <a href="https://bazel.build/rules/lib/dict">Dictionary: Label -> String</a> | optional |  `{}`  |
| <a id="csharp_grpc_library-runtime_dlls"></a>runtime_dlls |  Precompiled runtime implementation assembly DLL files.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_grpc_library-sdk"></a>sdk |  Project SDK the target follows, the same as the `Sdk` of an MSBuild project. `Microsoft.NET.Sdk.Web` adds the ASP.NET Core implicit usings, references `Microsoft.AspNetCore.App` and, for an executable, turns on server garbage collection (MSBuild `ServerGarbageCollection`) in its runtimeconfig.json, which `runtime_config_options` can override. Other executables use workstation garbage collection and the default roll forward, which stays on their own .NET major version, like dotnet build. `Microsoft.NET.Sdk.Worker` adds the Microsoft.Extensions hosting usings and, as in MSBuild, no reference, so the target also needs `framework_references = ["Microsoft.AspNetCore.App"]` or the Microsoft.Extensions.Hosting NuGet package. `Microsoft.NET.Sdk.Razor` compiles `.razor` and `.cshtml` srcs like `Microsoft.NET.Sdk.Web`, as in a Razor class library (`dotnet new razorclasslib`), and adds nothing else, so the component types come from a package such as Microsoft.AspNetCore.Components.Web.   | String | optional |  `"Microsoft.NET.Sdk"`  |
| <a id="csharp_grpc_library-target_framework"></a>target_framework |  Target framework moniker, one of net8.0, net9.0, net10.0, net11.0. Picks the SDK, reference pack, and runtime the target builds and runs against, so its .NET version must be listed in `dotnet_versions` of `csharp.toolchain`. When unset, the target uses the framework of the target that depends on it, or the newest version in the root module's `dotnet_versions` when built directly. A library left unset that a dependent builds for a framework other than that default writes its outputs to `<name>_<framework>/`, like `bin/<framework>` in dotnet build, so one app can use it built for two frameworks. So a binary pinned to another framework, or `--//csharp/settings:target_framework`, moves the libraries it builds under `<name>_<framework>/`. An app that gets a library built for two frameworks compiles against, loads and stages the copy built for its own framework, else the first in dependency order. A dependency can't target a newer framework than the target that uses it.   | String | optional |  `""`  |
| <a id="csharp_grpc_library-target_type"></a>target_type |  Compiler target type output flag.   | String | optional |  `"library"`  |
| <a id="csharp_grpc_library-usings"></a>usings |  Namespaces imported into every source file, the same as MSBuild `<Using Include="..." />` items. Only namespaces work here, not the `Alias` or `Static` forms of those items. They are written as `global using` directives next to the implicit usings, and also when `implicit_usings = False`.   | List of strings | optional |  `[]`  |
| <a id="csharp_grpc_library-version"></a>version |  Version of the assembly, the same as MSBuild `Version`, for example `2.3.4` or `2.3.4-beta.1`. Like dotnet build, `AssemblyInformationalVersion` is this value, and `AssemblyVersion` and `AssemblyFileVersion` are its numeric part before `-` or `+` padded to four numbers, `2.3.4.0`. Used when `generate_assembly_info` is True.   | String | optional |  `"1.0.0"`  |
| <a id="csharp_grpc_library-warn_as_error"></a>warn_as_error |  Treat compiler warnings as errors, the same as MSBuild `TreatWarningsAsErrors`. Warnings that `nowarn` suppresses, and CS1701 and CS1702, never fail the build.   | Boolean | optional |  `False`  |
| <a id="csharp_grpc_library-warning_level"></a>warning_level |  Compiler warning level, the same as MSBuild `WarningLevel`. The default `-1` uses the major version of the target framework like dotnet build, so `net10.0` compiles with `-warn:10` and reports the [warning waves](https://learn.microsoft.com/dotnet/csharp/language-reference/compiler-messages/warning-waves) up to .NET 10. Set `4` to report only the warnings from before warning waves. That drops only the newer CS warning waves. The SDK's CA rules still run, and each one is silenced with `dotnet_diagnostic.<id>.severity = none` in `editorconfig_files`.   | Integer | optional |  `-1`  |


<a id="csharp_proto_library"></a>

## csharp_proto_library

<pre>
load("@rules_csharp_proto//csharp:defs.bzl", "csharp_proto_library")

csharp_proto_library(<a href="#csharp_proto_library-name">name</a>, <a href="#csharp_proto_library-deps">deps</a>, <a href="#csharp_proto_library-srcs">srcs</a>, <a href="#csharp_proto_library-data">data</a>, <a href="#csharp_proto_library-resources">resources</a>, <a href="#csharp_proto_library-additional_compiler_options">additional_compiler_options</a>,
                     <a href="#csharp_proto_library-additional_files">additional_files</a>, <a href="#csharp_proto_library-allow_unsafe_blocks">allow_unsafe_blocks</a>, <a href="#csharp_proto_library-analyzers">analyzers</a>, <a href="#csharp_proto_library-compile_refs">compile_refs</a>, <a href="#csharp_proto_library-content">content</a>,
                     <a href="#csharp_proto_library-copy_to_output">copy_to_output</a>, <a href="#csharp_proto_library-defines">defines</a>, <a href="#csharp_proto_library-dlls">dlls</a>, <a href="#csharp_proto_library-editorconfig_files">editorconfig_files</a>, <a href="#csharp_proto_library-enable_aot_analyzer">enable_aot_analyzer</a>,
                     <a href="#csharp_proto_library-enable_configuration_binding_generator">enable_configuration_binding_generator</a>, <a href="#csharp_proto_library-enable_request_delegate_generator">enable_request_delegate_generator</a>,
                     <a href="#csharp_proto_library-enable_single_file_analyzer">enable_single_file_analyzer</a>, <a href="#csharp_proto_library-enable_trim_analyzer">enable_trim_analyzer</a>, <a href="#csharp_proto_library-enforce_code_style_in_build">enforce_code_style_in_build</a>,
                     <a href="#csharp_proto_library-exports">exports</a>, <a href="#csharp_proto_library-framework_references">framework_references</a>, <a href="#csharp_proto_library-generate_assembly_info">generate_assembly_info</a>,
                     <a href="#csharp_proto_library-generate_documentation_file">generate_documentation_file</a>, <a href="#csharp_proto_library-implicit_usings">implicit_usings</a>, <a href="#csharp_proto_library-internals_visible_to">internals_visible_to</a>, <a href="#csharp_proto_library-langversion">langversion</a>,
                     <a href="#csharp_proto_library-native_libs">native_libs</a>, <a href="#csharp_proto_library-nowarn">nowarn</a>, <a href="#csharp_proto_library-nullable">nullable</a>, <a href="#csharp_proto_library-output_assembly">output_assembly</a>, <a href="#csharp_proto_library-plugins">plugins</a>, <a href="#csharp_proto_library-proto">proto</a>, <a href="#csharp_proto_library-publish_trimmed">publish_trimmed</a>,
                     <a href="#csharp_proto_library-reference_aliases">reference_aliases</a>, <a href="#csharp_proto_library-runtime_dlls">runtime_dlls</a>, <a href="#csharp_proto_library-sdk">sdk</a>, <a href="#csharp_proto_library-target_framework">target_framework</a>, <a href="#csharp_proto_library-target_type">target_type</a>, <a href="#csharp_proto_library-usings">usings</a>,
                     <a href="#csharp_proto_library-version">version</a>, <a href="#csharp_proto_library-warn_as_error">warn_as_error</a>, <a href="#csharp_proto_library-warning_level">warning_level</a>)
</pre>

Compiles Protocol Buffer definitions into a C# assembly library.

**ATTRIBUTES**


| Name  | Description | Type | Mandatory | Default |
| :------------- | :------------- | :------------- | :------------- | :------------- |
| <a id="csharp_proto_library-name"></a>name |  A unique name for this target.   | <a href="https://bazel.build/concepts/labels#target-names">Name</a> | required |  |
| <a id="csharp_proto_library-deps"></a>deps |  Direct dependency libraries.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_proto_library-srcs"></a>srcs |  C# source files to compile.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_proto_library-data"></a>data |  Files and targets needed at run time. Their files and runfiles join the runfiles of this target and of every executable that depends on it, along with the `content` of libraries it depends on.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_proto_library-resources"></a>resources |  Files to embed in the assembly, the same as MSBuild `EmbeddedResource`, each mapped to its manifest resource name. An empty name defaults to `<output_assembly>.<file name>`. A `.resx` file is compiled to `.resources` first and its default name ends in `.resources`, so `new ResourceManager("<output_assembly>.Strings", assembly)` reads `Strings.resx`. Like dotnet build, a culture specific file such as `Strings.fr.resx` goes into the satellite assembly `fr/<output_assembly>.resources.dll` instead, named `<output_assembly>.Strings.fr.resources` by default, so that ResourceManager returns its strings for the `fr` culture. A name whose part before `.resx` is not a culture, such as `Strings.dev.resx`, stays in the main assembly. Only string entries are supported in `.resx` files, and an entry with a `type` or `mimetype` fails the build.   | <a href="https://bazel.build/rules/lib/dict">Dictionary: Label -> String</a> | optional |  `{}`  |
| <a id="csharp_proto_library-additional_compiler_options"></a>additional_compiler_options |  Extra `csc` tokens appended after the rule's own flags, the same as MSBuild `AdditionalOptions`. Each entry is one token such as `-checked+` or `-highentropyva-`. `$(location)` of a file in `additional_files` expands to its path, as in `-keyfile:$(location key.snk)`. Prefer the dedicated attributes (`defines`, `nowarn`, `langversion`, `warning_level`, `warn_as_error`) when they cover the flag. Empty entries and response files that start with `@` fail analysis.   | List of strings | optional |  `[]`  |
| <a id="csharp_proto_library-additional_files"></a>additional_files |  Files that analyzers and source generators read, such as `BannedSymbols.txt`, `PublicAPI.Shipped.txt` or `stylecop.json`, passed to the compiler with `-additionalfile`, the same as MSBuild `AdditionalFiles` items. They are inputs of the compile, so an edit recompiles and a sandbox or remote executor sees them. This target only. Dependents don't get them.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_proto_library-allow_unsafe_blocks"></a>allow_unsafe_blocks |  Allows `unsafe` code, the same as MSBuild `AllowUnsafeBlocks`. Without it the compiler rejects any `unsafe` block or member with CS0227.   | Boolean | optional |  `False`  |
| <a id="csharp_proto_library-analyzers"></a>analyzers |  Precompiled Roslyn analyzer DLL files.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_proto_library-compile_refs"></a>compile_refs |  Precompiled reference assembly DLL files.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_proto_library-content"></a>content |  Static files placed in the app directory of every `csharp_binary` and `csharp_test` that depends on this library, at their path relative to their package, so `cfg/app.json` lands at `cfg/app.json`. Same as MSBuild `Content` items with `CopyToOutputDirectory` in a referenced project. Use `copy_to_output` to pick another path.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_proto_library-copy_to_output"></a>copy_to_output |  Files mapped to paths in the app directory, the same as MSBuild items with `CopyToOutputDirectory` and a `Link` path. An empty path keeps the file name. On a library they land in the app directory of every `csharp_binary` and `csharp_test` that depends on it.   | <a href="https://bazel.build/rules/lib/dict">Dictionary: Label -> String</a> | optional |  `{}`  |
| <a id="csharp_proto_library-defines"></a>defines |  Preprocessor symbols to define during compilation, the same as MSBuild `DefineConstants`. Every compilation mode except `-c opt` also defines `DEBUG` and `TRACE`, like the MSBuild Debug configuration. `-c opt` defines `TRACE` and `RELEASE` and turns on optimizations, like the Release configuration. Like dotnet build, every target also gets the symbols of its target framework: `NET`, `NETCOREAPP`, `NET<major>_0`, `NET5_0_OR_GREATER` up to `NET<major>_0_OR_GREATER`, and `NETCOREAPP1_0_OR_GREATER` up to `NETCOREAPP3_1_OR_GREATER`. So a `net8.0` target defines `NET8_0` and `NET8_0_OR_GREATER` but not `NET9_0_OR_GREATER`.   | List of strings | optional |  `[]`  |
| <a id="csharp_proto_library-dlls"></a>dlls |  Precompiled implementation assembly DLL files.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_proto_library-editorconfig_files"></a>editorconfig_files |  `.editorconfig` and global analyzer config files passed to the compiler with `-analyzerconfig`, the same as MSBuild `EditorConfigFiles` items. Sections such as `[*.cs]` match source paths under the directory of the file, so keep a `.editorconfig` next to or above the sources it covers. Severity settings such as `dotnet_diagnostic.CS8618.severity = none` apply to compiler warnings and to the SDK's CA analyzers, which every target runs like dotnet build. Other analyzer rules take effect only when their package is in `plugins` or `deps`.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_proto_library-enable_aot_analyzer"></a>enable_aot_analyzer |  Reports code that native AOT can't compile, with the analyzers of the toolchain's Microsoft.NET.ILLink.Tasks pack, the same as MSBuild `EnableAotAnalyzer`. The SDK turns it on for `PublishAot` and `IsAotCompatible`, and `sync --from-csproj` sets it from the project.   | Boolean | optional |  `False`  |
| <a id="csharp_proto_library-enable_configuration_binding_generator"></a>enable_configuration_binding_generator |  Runs the configuration binding generator of the ASP.NET Core targeting pack, which writes the `Bind` and `Get` calls on configuration at compile time, the same as MSBuild `EnableConfigurationBindingGenerator`. The SDK turns it on for apps with `PublishTrimmed` or `PublishAot`, and `sync --from-csproj` sets it from the project.   | Boolean | optional |  `False`  |
| <a id="csharp_proto_library-enable_request_delegate_generator"></a>enable_request_delegate_generator |  Runs the request delegate generator of the ASP.NET Core targeting pack, which writes the minimal API endpoints at compile time, the same as MSBuild `EnableRequestDelegateGenerator`. The SDK turns it on for apps with `PublishTrimmed` or `PublishAot`, and `sync --from-csproj` sets it from the project.   | Boolean | optional |  `False`  |
| <a id="csharp_proto_library-enable_single_file_analyzer"></a>enable_single_file_analyzer |  Reports code that breaks in a single-file app, with the analyzers of the toolchain's Microsoft.NET.ILLink.Tasks pack, the same as MSBuild `EnableSingleFileAnalyzer`. The SDK turns it on for `PublishSingleFile`, `PublishAot` and `IsAotCompatible`, and `sync --from-csproj` sets it from the project.   | Boolean | optional |  `False`  |
| <a id="csharp_proto_library-enable_trim_analyzer"></a>enable_trim_analyzer |  Reports code that trimming can break, with the analyzers of the toolchain's Microsoft.NET.ILLink.Tasks pack, the same as MSBuild `EnableTrimAnalyzer`. The SDK turns it on for `PublishTrimmed`, `PublishAot` and `IsTrimmable`, and `sync --from-csproj` sets it from the project.   | Boolean | optional |  `False`  |
| <a id="csharp_proto_library-enforce_code_style_in_build"></a>enforce_code_style_in_build |  Runs the toolchain SDK's C# code style analyzers during the build, the same as MSBuild `EnforceCodeStyleInBuild`. Set the severity of each rule in `editorconfig_files`. `sync --from-csproj` sets it from the project.   | Boolean | optional |  `False`  |
| <a id="csharp_proto_library-exports"></a>exports |  Dependencies exported to downstream consumers.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_proto_library-framework_references"></a>framework_references |  Shared frameworks this target uses, the same as MSBuild `FrameworkReference` items. The only supported value is `"Microsoft.AspNetCore.App"`, since `Microsoft.NETCore.App` is always referenced. A target gets the framework's reference assemblies at compile time, and everything that depends on it gets them too, so an executable lists the framework in its runtimeconfig.json and the runtime loads it. `sdk = "Microsoft.NET.Sdk.Web"` implies `"Microsoft.AspNetCore.App"`.   | List of strings | optional |  `[]`  |
| <a id="csharp_proto_library-generate_assembly_info"></a>generate_assembly_info |  Generate `AssemblyCompany`, `AssemblyConfiguration`, `AssemblyTitle`, `AssemblyProduct`, `AssemblyVersion`, `AssemblyFileVersion` and `AssemblyInformationalVersion` attributes, like MSBuild `GenerateAssemblyInfo`. Company, title and product are the assembly name, the configuration is `Release` under `-c opt` and `Debug` otherwise, and the three versions come from `version`. Set it to False to declare them in a source instead, for example one from a stamped genrule. A target that declares one of these attributes itself needs `generate_assembly_info = False`. The `TargetFramework` and `InternalsVisibleTo` attributes are generated either way.   | Boolean | optional |  `True`  |
| <a id="csharp_proto_library-generate_documentation_file"></a>generate_documentation_file |  Writes the `///` comments to `<assembly>.xml` next to the dll, the same as MSBuild `GenerateDocumentationFile`. IDEs read that file to show the docs for anyone who references the assembly. Like MSBuild, the compiler then warns with CS1591 for each public member that has no `///` comment, which fails the build under `warn_as_error` unless `nowarn` lists it.   | Boolean | optional |  `False`  |
| <a id="csharp_proto_library-implicit_usings"></a>implicit_usings |  Synthesize implicit global usings namespace imports.   | Boolean | optional |  `True`  |
| <a id="csharp_proto_library-internals_visible_to"></a>internals_visible_to |  Friend assembly names, the same as MSBuild `InternalsVisibleTo` items. Each friend compiles against a reference assembly that keeps internal members. Every other dependent compiles against a public reference assembly without them, so an internal edit only recompiles the friends.   | List of strings | optional |  `[]`  |
| <a id="csharp_proto_library-langversion"></a>langversion |  C# language version, the same as MSBuild `LangVersion`, such as `13`, `latest` or `preview`. Unset, it is the default C# version of the target framework like dotnet build, so `net8.0` compiles as C# 12 and `net10.0` as C# 14, whichever SDK compiles. See [C# language versioning](https://learn.microsoft.com/dotnet/csharp/language-reference/language-versioning).   | String | optional |  `""`  |
| <a id="csharp_proto_library-native_libs"></a>native_libs |  Shared libraries for `DllImport`, such as a `cc_shared_library`. They land next to the app's dll, with the shared libraries in their runfiles, for every app that depends on this target. A plain `cc_library` needs a `cc_shared_library` around it.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_proto_library-nowarn"></a>nowarn |  Compiler diagnostic codes to suppress, the same as MSBuild `NoWarn`. CS1701 and CS1702 are always suppressed like in MSBuild, so a target on a newer framework than its dependencies builds quietly.   | List of strings | optional |  `[]`  |
| <a id="csharp_proto_library-nullable"></a>nullable |  Nullable context, the same as MSBuild `Nullable`: `enable`, `disable`, `warnings` or `annotations`. The default `enable` matches the `dotnet new` templates. A project with no `<Nullable>` compiles with `disable`, so set `nullable = "disable"` for code that has not moved to nullable reference types.   | String | optional |  `"enable"`  |
| <a id="csharp_proto_library-output_assembly"></a>output_assembly |  Name of the compiled assembly, the same as MSBuild `AssemblyName`. Defaults to the target name, or its last part when the name has a slash. It names the dll, pdb and reference assembly, and for executables the runtimeconfig.json and deps.json, and it is the default prefix of embedded resource names. The executable Bazel runs keeps the target name. Two assemblies with the same name can't load into one app, so an executable fails analysis when two of its assemblies share a name and one of them is built from sources.   | String | optional |  `""`  |
| <a id="csharp_proto_library-plugins"></a>plugins |  Roslyn analyzer and generator plugins.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_proto_library-proto"></a>proto |  The `proto_library` whose `.proto` files this target compiles to C#. Protos it imports from other `proto_library` targets aren't compiled here. Put a `csharp_proto_library` for each of those in `deps` or `exports`, the same as a `ProjectReference` to the project that compiles them, directly or through a `csharp_library` that exports it. Analysis fails and names the missing protos otherwise. The well-known types such as `google/protobuf/timestamp.proto` come from the `Google.Protobuf` package.   | <a href="https://bazel.build/concepts/labels">Label</a> | required |  |
| <a id="csharp_proto_library-publish_trimmed"></a>publish_trimmed |  Compiles the target as part of a trimmed app, the same as MSBuild `PublishTrimmed`, which `PublishAot` turns on too. Like dotnet build, its compiles pass the analyzers of the toolchain's Microsoft.NET.ILLink.Tasks pack, with trim analysis off unless `enable_trim_analyzer` turns it on. `sync --from-csproj` sets both from the project.   | Boolean | optional |  `False`  |
| <a id="csharp_proto_library-reference_aliases"></a>reference_aliases |  Extern aliases for targets in `deps`, the same as MSBuild `Aliases` on a `PackageReference` or `ProjectReference`. Each value is a comma separated list of alias names, and `global` keeps the reference in the global namespace too. For example `{"@nuget//:System.Collections.Immutable": "global,SCI"}` lets the sources write `extern alias SCI;`. The aliases apply to the target's own assemblies, not to those of its dependencies.   | <a href="https://bazel.build/rules/lib/dict">Dictionary: Label -> String</a> | optional |  `{}`  |
| <a id="csharp_proto_library-runtime_dlls"></a>runtime_dlls |  Precompiled runtime implementation assembly DLL files.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="csharp_proto_library-sdk"></a>sdk |  Project SDK the target follows, the same as the `Sdk` of an MSBuild project. `Microsoft.NET.Sdk.Web` adds the ASP.NET Core implicit usings, references `Microsoft.AspNetCore.App` and, for an executable, turns on server garbage collection (MSBuild `ServerGarbageCollection`) in its runtimeconfig.json, which `runtime_config_options` can override. Other executables use workstation garbage collection and the default roll forward, which stays on their own .NET major version, like dotnet build. `Microsoft.NET.Sdk.Worker` adds the Microsoft.Extensions hosting usings and, as in MSBuild, no reference, so the target also needs `framework_references = ["Microsoft.AspNetCore.App"]` or the Microsoft.Extensions.Hosting NuGet package. `Microsoft.NET.Sdk.Razor` compiles `.razor` and `.cshtml` srcs like `Microsoft.NET.Sdk.Web`, as in a Razor class library (`dotnet new razorclasslib`), and adds nothing else, so the component types come from a package such as Microsoft.AspNetCore.Components.Web.   | String | optional |  `"Microsoft.NET.Sdk"`  |
| <a id="csharp_proto_library-target_framework"></a>target_framework |  Target framework moniker, one of net8.0, net9.0, net10.0, net11.0. Picks the SDK, reference pack, and runtime the target builds and runs against, so its .NET version must be listed in `dotnet_versions` of `csharp.toolchain`. When unset, the target uses the framework of the target that depends on it, or the newest version in the root module's `dotnet_versions` when built directly. A library left unset that a dependent builds for a framework other than that default writes its outputs to `<name>_<framework>/`, like `bin/<framework>` in dotnet build, so one app can use it built for two frameworks. So a binary pinned to another framework, or `--//csharp/settings:target_framework`, moves the libraries it builds under `<name>_<framework>/`. An app that gets a library built for two frameworks compiles against, loads and stages the copy built for its own framework, else the first in dependency order. A dependency can't target a newer framework than the target that uses it.   | String | optional |  `""`  |
| <a id="csharp_proto_library-target_type"></a>target_type |  Compiler target type output flag.   | String | optional |  `"library"`  |
| <a id="csharp_proto_library-usings"></a>usings |  Namespaces imported into every source file, the same as MSBuild `<Using Include="..." />` items. Only namespaces work here, not the `Alias` or `Static` forms of those items. They are written as `global using` directives next to the implicit usings, and also when `implicit_usings = False`.   | List of strings | optional |  `[]`  |
| <a id="csharp_proto_library-version"></a>version |  Version of the assembly, the same as MSBuild `Version`, for example `2.3.4` or `2.3.4-beta.1`. Like dotnet build, `AssemblyInformationalVersion` is this value, and `AssemblyVersion` and `AssemblyFileVersion` are its numeric part before `-` or `+` padded to four numbers, `2.3.4.0`. Used when `generate_assembly_info` is True.   | String | optional |  `"1.0.0"`  |
| <a id="csharp_proto_library-warn_as_error"></a>warn_as_error |  Treat compiler warnings as errors, the same as MSBuild `TreatWarningsAsErrors`. Warnings that `nowarn` suppresses, and CS1701 and CS1702, never fail the build.   | Boolean | optional |  `False`  |
| <a id="csharp_proto_library-warning_level"></a>warning_level |  Compiler warning level, the same as MSBuild `WarningLevel`. The default `-1` uses the major version of the target framework like dotnet build, so `net10.0` compiles with `-warn:10` and reports the [warning waves](https://learn.microsoft.com/dotnet/csharp/language-reference/compiler-messages/warning-waves) up to .NET 10. Set `4` to report only the warnings from before warning waves. That drops only the newer CS warning waves. The SDK's CA rules still run, and each one is silenced with `dotnet_diagnostic.<id>.severity = none` in `editorconfig_files`.   | Integer | optional |  `-1`  |


<a id="csharp_proto_sources"></a>

## csharp_proto_sources

<pre>
load("@rules_csharp_proto//csharp:defs.bzl", "csharp_proto_sources")

csharp_proto_sources(<a href="#csharp_proto_sources-name">name</a>, <a href="#csharp_proto_sources-grpc">grpc</a>, <a href="#csharp_proto_sources-proto">proto</a>)
</pre>

Generates C# from the `.proto` files of one `proto_library`, without compiling it.
Put this target in the `srcs` of a `csharp_library`, `csharp_binary` or `csharp_test` to compile
the generated code into that target, as `dotnet build` does for a project's `Protobuf` items.
That target needs the `Google.Protobuf` package, and `Grpc.Core.Api` when `grpc` is True.

**ATTRIBUTES**


| Name  | Description | Type | Mandatory | Default |
| :------------- | :------------- | :------------- | :------------- | :------------- |
| <a id="csharp_proto_sources-name"></a>name |  A unique name for this target.   | <a href="https://bazel.build/concepts/labels#target-names">Name</a> | required |  |
| <a id="csharp_proto_sources-grpc"></a>grpc |  Also generate gRPC client and service code with the `@rules_csharp_proto//csharp/toolchains:grpc_toolchain_type` toolchain.   | Boolean | optional |  `False`  |
| <a id="csharp_proto_sources-proto"></a>proto |  The `proto_library` whose direct `.proto` files generate C#.   | <a href="https://bazel.build/concepts/labels">Label</a> | required |  |


