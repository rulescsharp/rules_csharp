# rules_csharp

Bazel rules that build, run and test C# with a hermetic .NET SDK. `csharp_library`, `csharp_binary` and
`csharp_test` targets take the place of `.csproj` files, their attributes map to familiar MSBuild items and
properties, and NuGet packages come from the `packages.lock.json` that `dotnet restore` writes. The rules
cover C# only.

## Install

Add this to `MODULE.bazel`:

```starlark
bazel_dep(name = "rules_csharp", version = "0.13.0")

csharp = use_extension("@rules_csharp//csharp:extensions.bzl", "csharp")
use_repo(csharp, "dotnet_toolchains")

register_toolchains("@dotnet_toolchains//:all")
```

The extension downloads a hermetic .NET SDK, so nothing needs to be installed on the machine. Each SDK is the
repository `dotnet_exec_<version>_<platform>`, such as `dotnet_exec_10_0_116_linux_x86_64`. The older
`dotnet_sdk_<version>_<platform>` names still work and point to the same repositories.
The reference assemblies don't depend on the platform, so they come once per version from the
`Microsoft.NETCore.App.Ref` and `Microsoft.AspNetCore.App.Ref` packages, in `dotnet_ref_<version>` and
`dotnet_aspnetcore_ref_<version>`. An app runs on the ASP.NET Core runtime archive of its target platform, which
also holds that platform's `dotnet`, in `dotnet_runtime_<version>_<platform>`, and its apphost comes from the
`Microsoft.NETCore.App.Host.<rid>` package in `dotnet_apphost_<version>_<platform>`, so a cross build doesn't
download the target platform's SDK at all.

Like dotnet build, every target framework compiles with the newest configured SDK, so a build that targets
`net8.0` and `net10.0` downloads one SDK for each platform it runs on. Reference packs always come from
their `.nupkg` packages once per version, never from an SDK archive. With `use_public_sources = False`
or a custom version, each framework's runtime and apphost come from its own SDK. An unset `langversion` is the target framework's default C#
version, so `net8.0` still compiles as C# 12. Library tests run vstest from the
`Microsoft.TestPlatform.Portable` package in `csharp_vstest`, on each test's own runtime. Only `csharp_test` fetches it.

## Example

From [examples/](examples/):

```starlark
load("@rules_csharp//csharp:defs.bzl", "csharp_binary", "csharp_library", "csharp_test")

csharp_library(
    name = "greeter",
    srcs = ["Greeter.cs"],
    generate_documentation_file = True,
    target_framework = "net8.0",
)

csharp_binary(
    name = "hello",
    srcs = ["Hello.cs"],
    deps = [":greeter"],
)

csharp_test(
    name = "greeter_test",
    srcs = ["GreeterTest.cs"],
    target_framework = "net8.0",
    deps = [":greeter"],
)
```

`bazel run //:hello` prints `Hello, Bazel!`, a note that it's a Debug build and a line guarded by
`#if NET8_0_OR_GREATER`, and `bazel test //:greeter_test` runs the test. Bazel's default and `-c dbg` builds match
the MSBuild Debug configuration and define `DEBUG` and `TRACE`. `-c opt` matches Release, with optimizations on and
`TRACE` and `RELEASE` defined, so `bazel run -c opt //:hello` says it's a Release build instead. Every target also
gets the same target framework symbols as dotnet build, such as `NET8_0` and `NET8_0_OR_GREATER` for `net8.0`, and
CS1701 and CS1702 stay off like in MSBuild, so `hello` on `net10.0` builds over the `net8.0` `greeter` without a
warning, even with `warn_as_error`. Like a dotnet build console app, binaries and tests run with workstation garbage
collection and roll forward only within their own .NET major version. `generate_documentation_file` also writes
`greeter.xml` next to `greeter.dll`, so IDEs show the `///` docs to anything that references the library.

[examples/web](examples/web/) uses ASP.NET Core from a library through `framework_references`, checks
that library against an `.editorconfig` through `editorconfig_files`, names the app assembly with
`output_assembly` and reads a `data` file through [`//csharp/runfiles`](csharp/runfiles/). `bazel run //web` prints `200 Hello, web!`.

These attributes do the same job as the MSBuild items and properties of a `.csproj`:

| MSBuild | rules_csharp |
| --- | --- |
| `<FrameworkReference Include="Microsoft.AspNetCore.App" />` | `framework_references = ["Microsoft.AspNetCore.App"]` |
| `<AssemblyName>` | `output_assembly` |
| `<EditorConfigFiles Include=".editorconfig" />` | `editorconfig_files = [".editorconfig"]` |
| `<AdditionalFiles Include="BannedSymbols.txt" />` | `additional_files = ["BannedSymbols.txt"]` |
| `<AllowUnsafeBlocks>true</AllowUnsafeBlocks>` | `allow_unsafe_blocks = True` |
| `<GenerateDocumentationFile>true</GenerateDocumentationFile>` | `generate_documentation_file = True` |
| `<DefineConstants>` | `defines` |
| `<Using Include="Xunit" />` | `usings = ["Xunit"]` |
| `<WarningLevel>4</WarningLevel>` | `warning_level = 4` |
| `<Nullable>disable</Nullable>` | `nullable = "disable"` |
| `dotnet build -c Release` | `bazel build -c opt` |

Like dotnet build, every compile runs the SDK's CA analyzers with the `AnalysisLevel` defaults of its target
framework, so `catch (Exception e) { throw e; }` warns CA2200 and fails under `warn_as_error`. To silence a rule, set
`dotnet_diagnostic.CA2200.severity = none` in a file listed in `editorconfig_files`. `warning_level = 4` drops only the
newer CS warning waves and leaves the CA rules on. A target that brings the
`Microsoft.CodeAnalysis.NetAnalyzers` package through `plugins` or `deps` runs that version instead of the SDK's.

## Testing with MSTest or xUnit

Set `target_type = "library"` and depend on `Microsoft.NET.Test.Sdk` plus a framework and its adapter
from the [`nuget` extension](csharp/extensions.bzl). The test then runs under VSTest, the same runner
as `dotnet test`. The packages come from a `packages.lock.json`. Write it with the toolchain's SDK from
the directory of a `.csproj` that lists the `PackageReference` items, so no installed .NET is needed.
It always runs the toolchain's SDK version, so a `global.json` that pins another SDK makes it fail:

```sh
bazel run @rules_csharp//csharp:dotnet -- restore --use-lock-file
```

Add the extension to `MODULE.bazel` and make its `@nuget` hub visible:

```starlark
nuget = use_extension("@rules_csharp//csharp:extensions.bzl", "nuget")
nuget.from_lock(packages_lock_json = "//:packages.lock.json")
use_repo(nuget, "nuget")
```

A lock from a project with a `ProjectReference` works as is. Its `Project` entry is skipped, so give
the referenced project a `csharp_library` and put that in `deps`.

Then the test depends on the packages. From [examples/](examples/):

```starlark
csharp_test(
    name = "greeter_mstest",
    srcs = ["GreeterMSTest.cs"],
    shard_count = 2,
    target_framework = "net8.0",
    target_type = "library",
    usings = ["Microsoft.VisualStudio.TestTools.UnitTesting"],
    deps = [
        ":greeter",
        "@nuget//:MSTest.TestAdapter",
        "@nuget//:MSTest.TestFramework",
        "@nuget//:Microsoft.NET.Test.Sdk",
    ],
)
```

A test from `dotnet new mstest` ports without edits once its `<Using>` item moves to `usings`, and
MSTest 4 works through its `MSTest` metapackage alone:

```starlark
csharp_test(
    name = "mstest4_template_test",
    srcs = [
        "MSTestSettings.cs",
        "Test1.cs",
    ],
    target_type = "library",
    usings = ["Microsoft.VisualStudio.TestTools.UnitTesting"],
    deps = ["@nuget//:MSTest"],
)
```

An xUnit v3 test needs no handwritten `Main`. Its MSBuild targets generate one, and a library test that
depends on `xunit.v3` gets the same one, so its VSTest adapter can start the test:

```starlark
csharp_test(
    name = "xunit3_test",
    srcs = ["XunitV3Test.cs"],
    target_type = "library",
    deps = [
        "@nuget//:Microsoft.NET.Test.Sdk",
        "@nuget//:xunit.runner.visualstudio",
        "@nuget//:xunit.v3",
    ],
)
```

That generated `Main` must be the test's only entry point. A source file with its own `Main` fails with CS0017, and
one with top-level statements takes over with warning CS7022, so the test runs that program instead of xUnit, or
fails to build with `warn_as_error`.

A test that runs no tests fails, so a missing adapter or a filter that matches nothing can't pass by
accident. `test_filter` and `--test_filter` take a VSTest
[filter](https://learn.microsoft.com/dotnet/core/testing/selective-unit-tests) such as
`TestCategory=Fast`.

With `shard_count`, each shard runs its own share of the test cases. Cases that share a name, like the
rows of a data driven test, stay together in one shard. xUnit v2 only applies trait filters while
running, not while listing, so a sharded xUnit test whose filter matches nothing passes instead of
failing.

### Per-test results in test.xml

Each library test writes one `<testcase>` per test, with the failure message and stack trace, to the
`test.xml` Bazel collects, so CI and result viewers that read JUnit XML show every case. A run that
fails outside any one test, like a test that crashes the test host or a filter that matches nothing,
also gets a `<testcase>` with an `<error>` that holds VSTest's reason. The TRX report
VSTest writes is in the test's undeclared outputs (`test.outputs/`). A test that sets
`target_framework` builds in a configuration for it, so its files are under
`bazel-out/<config>-ST-<hash>/testlogs/` instead of behind the `bazel-testlogs` link. Tools that read
Bazel's build event protocol find them either way.

An exe test (the default `target_type`) runs its own `Main`. It owns sharding and `test.xml` itself
through Bazel's [test environment](https://bazel.build/reference/test-encyclopedia).

## Supported versions

- Bazel 7.2 or newer, including 8 and 9, with Bzlmod only.
- .NET SDK 8.0.428, 9.0.321 and 10.0.116 by default, which makes `net8.0`, `net9.0` and `net10.0` available.
  Apps built with them ship runtimes 8.0.34, 9.0.23 and 10.0.16. .NET 8 and 9 reached end of support on
  November 10, 2026, so 8.0.34 and 9.0.23 are their last patches and get no more security fixes.
  Pinning the earlier defaults 8.0.403, 9.0.200, 10.0.100 or 10.0.115 still works without `sdk_checksums`.
  A target without `target_framework` gets the framework of the target that depends on it, or the newest
  configured one. A dependency can't target a newer framework than the target that uses it, the same
  rule `dotnet restore` enforces with NU1201.
  Set `dotnet_versions` on the `csharp.toolchain` tag to pick other SDKs. rules_csharp also knows the
  checksums of SDK 11.0.101, so this is all `net11.0` needs:

  ```starlark
  csharp.toolchain(dotnet_versions = ["8.0.428", "9.0.321", "10.0.116", "11.0.101"])
  ```

  With 11.0.101 listed, targets without `target_framework` build on `net11.0`. Other versions need
  `sdk_checksums`. A target whose framework has no configured SDK fails with an error that names the
  framework and, when rules_csharp knows one, the SDK version to add.
- Linux and macOS on x86_64 and arm64, and Windows on x64 and Arm64. A binary built for macOS gets an
  ad hoc code signature like one from `dotnet build`, so it launches on Apple Silicon. Every framework
  signs with the newest configured SDK, so building one on Linux or Windows needs a .NET 10 or later SDK
  in `dotnet_versions`, since older SDKs can only sign on a Mac. net8.0 apps sign fine next to 10.0.
- NuGet packages get their `runtimes/` files for `linux-x64`, `linux-arm64`, `osx-arm64`, `osx-x64`,
  `win-x64` and `win-arm64`. Like `dotnet restore`, each RID falls back along the
  [RID graph](https://learn.microsoft.com/en-us/dotnet/core/rid-catalog) to the first match:
  `linux-x64` and `linux-arm64` to `linux` and then `unix`, `osx-arm64` and `osx-x64` to `osx`
  and then `unix`, and `win-x64` and `win-arm64` to `win`. A package with none of them uses its `lib/` files.

`bazel coverage` on Windows needs Bazel 9 or later.

On Bazel 8 and newer, compiles support `--experimental_output_paths=strip`, so a library built in two
configurations compiles once. Bazel 7 accepts the flag and runs compiles unmapped.

## Running fully offline

By default the SDK comes from `mirror_urls` first and then from Microsoft's download CDN, and NuGet
packages come from `local_package_dirs` and `feeds` first and then from nuget.org. To download only
from private sources, turn the public ones off on both extensions:

```starlark
csharp = use_extension("@rules_csharp//csharp:extensions.bzl", "csharp")
csharp.toolchain(
    dotnet_versions = ["8.0.404"],
    mirror_urls = ["https://artifacts.example.com/dotnet"],
    sdk_checksums = {
        "dotnet-sdk-8.0.404-linux-x64.tar.gz": "<sha512 from releases.json>",
        "microsoft.netcore.app.ref.8.0.11.nupkg": "<sha256 or SRI>",
        "microsoft.aspnetcore.app.ref.8.0.11.nupkg": "<sha256 or SRI>",
    },
    use_public_sources = False,
)

nuget = use_extension("@rules_csharp//csharp:extensions.bzl", "nuget")
nuget.from_lock(
    feeds = ["https://artifacts.example.com/nuget/v3/flatcontainer"],
    packages_lock_json = "//:packages.lock.json",
    use_public_sources = False,
)
use_repo(nuget, "nuget")
```

- `use_public_sources = False` works like `<clear />` at the top of `<packageSources>` in a
  NuGet.Config. A `nuget_config` that has `<clear />` turns public sources off by itself.
- A feed in `feeds` or `nuget_config` can be its v3 `index.json`, as in a NuGet.Config. Packages
  come from the `PackageBaseAddress/3.0.0` that `index.json` lists, the same place `dotnet restore`
  gets them.
- A `<packageSourceMapping>` in `nuget_config` works as it does for restore. Each package comes
  only from the sources whose pattern matches it best (an exact id, then the longest `Prefix.*`,
  then `*`), and a package that no pattern matches fails. With public sources on, nuget.org is
  the source with key `nuget.org`. `local_package_dirs` are not mapped.
- `sdk_checksums` pins any SDK version by archive and targeting pack `.nupkg` file name. Copy the `hash`
  for each SDK archive from the version's [releases.json](https://builds.dotnet.microsoft.com/dotnet/release-metadata/8.0/releases.json),
  and pin its `microsoft.netcore.app.ref.<pack version>.nupkg` and `microsoft.aspnetcore.app.ref.<pack version>.nupkg`
  by sha256 or SRI. The built-in versions are already pinned.
- A mirror or feed can also be a local directory as a `file://` URL, so a machine with no network
  can build from a copy on disk.
  Bazel 10 rejects a `file://` URL for another host, so reach a network share through a local
  mount or mapped drive such as `Z:\pkgs`.
- The mirror holds the SDK archives at `{mirror}/dotnet/Sdk/{version}/{archive}` (see `url_templates`),
  the targeting pack and ILLink pack nupkgs (such as `microsoft.netcore.app.ref.10.0.16.nupkg`,
  `microsoft.aspnetcore.app.ref.10.0.16.nupkg` and `microsoft.net.illink.tasks.10.0.16.nupkg`) at `{mirror}/`, `coverlet.console.10.1.0.nupkg` at `{mirror}/`
  for `bazel coverage`, and `microsoft.testplatform.portable.18.12.0.nupkg` at `{mirror}/` for `csharp_test`.
  With public sources on, Bazel also looks for apphost pack nupkgs at `{mirror}/` before nuget.org, and for
  runtime archives at `{mirror}/dotnet/aspnetcore/Runtime/{runtime version}/{archive}` before
  builds.dotnet.microsoft.com. With public sources off or a custom SDK version, the runtime and apphost come
  from the target platform's SDK archive.
- With public sources off, a package whose `contentHash` is empty in `packages.lock.json` fails
  instead of downloading unverified.
- On Bazel 8.5 and later, `MODULE.bazel.lock` keeps the sha256 of each package and the package
  base each `index.json` lists. So once a fetch has filled the repository cache, editing
  `packages.lock.json` needs the network only for new packages. That needs the lock file, so
  `--lockfile_mode=off` downloads everything again.

## NuGet packages in a library module

Each `nuget.from_lock` name is its own hub. A module that others depend on should pick a name of its
own, so its packages never mix with the root's `@nuget`:

```starlark
nuget = use_extension("@rules_csharp//csharp:extensions.bzl", "nuget")
nuget.from_lock(
    name = "mylib_nuget",
    packages_lock_json = "//:packages.lock.json",
)
use_repo(nuget, "mylib_nuget")
```

Its targets then depend on `@mylib_nuget//:Newtonsoft.Json`. Each hub has its own sources and
versions, so two hubs can pin different versions of one package. Tags with the same name share a hub.
When the root uses a hub, only the root's tags choose its sources, so a library that needs its own
feeds uses its own hub name.
A hub holds one version of each package, so two lock files of the root module that pin different
versions of a package in one hub fail the build. The error names both versions. Align them or give
the locks separate names. Locks in a dependency module only print the error, so they never break
the root build.

## Locating data files

Binaries and tests that need files from `data` use [`@rules_csharp//csharp/runfiles`](csharp/runfiles/).
Call `Runfiles.Create()` then `Rlocation("_main/path/to/file")` (or the module name instead of
`_main`). It reads `RUNFILES_MANIFEST_FILE` when Bazel sets it, which is the usual case on Windows,
and falls back to the runfiles directory otherwise. File names with spaces and files inside a data
directory resolve in both, and the directory itself resolves whenever the runfiles tree exists. See [examples/web](examples/web/).

A binary in `data` has no runfiles of its own, since its files are in the runfiles of the program
that starts it. Copy `Runfiles.EnvVars()` into `ProcessStartInfo.Environment` before starting it so
its own `Runfiles.Create()` finds them. See [examples/runfiles_env](examples/runfiles_env/).

A library that other modules depend on should pass its own assembly, as in
`Rlocation("my_dep/path/to/file", typeof(MyClass).Assembly)`. Then the first segment is read the
way that library's module sees it, so it can name its own `bazel_dep`s by their `repo_name` even when the
main module can't see them. Every assembly the rules build records its repository for this.

## Calling native code

`native_libs` on a `csharp_library`, `csharp_binary` or `csharp_test` takes shared libraries for
`DllImport`, such as a `cc_shared_library`. Every app that depends on the target gets them next to
its dll, where .NET looks for them, under `bazel run`, `bazel test` and straight from `bazel-bin`. A `cc_shared_library`'s `dynamic_deps` come along too.

```starlark
cc_shared_library(
    name = "add",
    shared_lib_name = select({
        "@platforms//os:macos": "libadd.dylib",
        "@platforms//os:windows": "add.dll",
        "//conditions:default": "libadd.so",
    }),
    deps = [":add_impl"],
)

csharp_binary(
    name = "native",
    srcs = ["Native.cs"],
    native_libs = [":add"],
)
```

`[DllImport("add")]` then finds the library. `shared_lib_name` gives it a file name .NET probes for on
each OS. A plain `cc_library` needs a `cc_shared_library` around it, and on Windows the C code has
to export its functions with `__declspec(dllexport)`. See [examples/native](examples/native/).

## Ship a binary

`bazel build` of a `csharp_binary` lists the launcher, dll, pdb, runtimeconfig, deps.json and one
`<name>_/dotnet` directory with the .NET runtime it links. The launcher finds everything through
`<name>_/`, so a package has to keep that layout. With
[rules_pkg](https://github.com/bazelbuild/rules_pkg):

```starlark
pkg_files(
    name = "hello_files",
    srcs = [":hello"],
    attributes = pkg_attributes(mode = "0755"),
    strip_prefix = strip_prefix.from_pkg(),
)

pkg_tar(
    name = "hello_tar",
    srcs = [":hello_files"],
)
```

Unpack the tar anywhere and run `./hello`. No installed .NET is needed. A plain
`pkg_tar(srcs = [":hello"])` flattens every path into the tar root, so the launcher can't find
`hello_/hello.dll` there. [examples/BUILD.bazel](examples/BUILD.bazel) has the full setup.

## Source generators

Every compile runs the source generators that ship in the targeting pack of its framework, the same
as `dotnet build`, so `[GeneratedRegex]`, `[LibraryImport]` and `[JsonSerializable]` work with no
extra setup. `[LibraryImport]` also needs `allow_unsafe_blocks = True`. Targets that use
`Microsoft.AspNetCore.App` also get its generators, such as `[LoggerMessage]`. Like `dotnet build`,
the request delegate and configuration binding generators only run for trimmed apps, so they're
off here. On `net10.0` and later the validation generator's interceptors are allowed, alongside the
namespaces NuGet packages enable and any `-features:InterceptorsNamespaces=` in
`additional_compiler_options`.
Generators that ship in a NuGet package run when the package is listed in `deps` or `plugins`.
A `csharp_analyzer_library` goes in `plugins`.
A generator reads the files in `additional_files` as its AdditionalFiles. See
[examples/additional_files](examples/additional_files/).

## Custom rules

A custom rule compiles C# the same way `csharp_library` does with `csharp_common.compile`. It
returns CSharpInfo, so the result works in `deps` of every C# rule.

```starlark
load("@rules_csharp//csharp:defs.bzl", "CSharpInfo", "csharp_common")

def _impl(ctx):
    src = ctx.actions.declare_file(ctx.label.name + ".cs")
    ctx.actions.write(src, "public static class Generated {}")
    return csharp_common.compile(ctx, srcs = [src], deps = ctx.attr.deps)

generated_library = rule(
    implementation = _impl,
    attrs = dict(csharp_common.attrs, deps = attr.label_list(providers = [CSharpInfo])),
    toolchains = csharp_common.toolchains,
)
```

[examples/custom_rule](examples/custom_rule) has a full one. See
[csharp_common.compile](docs/defs.md#csharp_commoncompile) for the parameters.

## IDE projects

The `csharp_ide` aspect writes `<name>.csharp_ide.json` for each C# target it reaches, with the
sources, target framework, defines, nullable context, warning settings, references and analyzers
that Bazel compiles it with, and for a binary or test its runtime config options.
`@rules_csharp//csharp:sync` builds the given patterns (default `//...`) with that aspect and writes
`<name>.bazel.csproj` next to each BUILD file, so C# Dev Kit, Rider and Visual Studio see the same
build as Bazel:

```sh
bazel run @rules_csharp//csharp:sync -- //src/...
```

C# dependencies in the main repository are referenced through the reference assemblies Bazel builds
for them, and each generated project reports its own reference assembly as `TargetRefPath`, so the IDE
compiles against what Bazel compiles against and still matches each reference to its project, which
keeps go to definition in the dependency's sources. Those reference assemblies are under `bazel-out`,
which sync builds, so run sync before opening the IDE. An IDE build of a project doesn't rebuild the
libraries it references, so they are only as fresh as the last sync. A target without
`target_framework` builds for the framework of each target that depends on it, and its project
targets the lowest of them, so every project that references it can.

Razor components and pages in `srcs` become `Content` items of the project, which the Web SDK compiles
with its Razor source generator in the root namespace of the Bazel build, the output assembly name.

NuGet and other external assemblies are referenced from the Bazel output base. sync writes its path on
this machine, along with the paths under `bazel-out` that name the CPU and compilation mode, to
`obj/<name>/bazel.props`, so the generated projects hold only what the BUILD file says, are the same
in every checkout and on every machine, and can be committed. Restore and IDE builds write under
`<output base>/csharp_ide/<package>/<name>/`, not the source tree, so `glob(["**/*.cs"])` never picks
up their generated files, projects in one directory keep their outputs apart, restore never touches
the workspace `packages.lock.json`, and `bazel clean --expunge` removes that output too. Without a
`bazel.props` a project falls back to `bin/<name>/` and `obj/<name>/`, so run sync after cloning.
sync also writes `bazel.slnx` at the workspace root, listing the projects of that run in sorted order,
in a folder per package so targets of the same name in two packages both fit, with paths relative to the root. `.slnx` is the XML solution format that `dotnet new sln` writes since
.NET SDK 10. To open the solution:

- VS Code with C# Dev Kit: open the workspace folder and choose `bazel.slnx` when Dev Kit asks which
  solution to use, or run "C#: Select Project" later.
- Rider: File > Open, then pick `bazel.slnx`.
- Visual Studio: File > Open > Project/Solution, then pick `bazel.slnx`. Use 17.14 or newer, which reads `.slnx`.

`dotnet build bazel.slnx` builds all of them from the command line. Syncing a subset of patterns lists
only that subset, so sync `//...` to keep one solution for the whole workspace.
Add `--check` to fail when a project or the solution is out of date. A file that sync would write again
unchanged is left alone, so rerunning sync keeps its modification time.

### Starting from existing projects

A workspace that already has SDK-style `.csproj` files can get its first BUILD files from sync:

```sh
bazel run @rules_csharp//csharp:sync -- --from-csproj
```

It evaluates each project with the toolchain's `dotnet msbuild`, without restoring or building, and writes a
`csharp_library`, `csharp_binary` or `csharp_test` into each directory that has no BUILD file yet. Sources,
`AssemblyName`, target framework, defines, project and package references and the other settings that have a
matching attribute carry over, including what `Directory.Build.props` sets. A Web SDK or Razor SDK project's
`.razor` and `.cshtml` files go into `srcs` with its `.cs` files, and a Razor class library
(`Sdk="Microsoft.NET.Sdk.Razor"`) gets `sdk = "Microsoft.NET.Sdk.Razor"`. `Content` and `None` items that
dotnet build copies next to the assembly, such as `appsettings.json`, become `content`. `Protobuf` items become a `proto_library` and a `csharp_proto_sources`, with `grpc = True` unless every item has `GrpcServices="None"`, and the project's target lists that generator in its `srcs` to compile the generated code into its own assembly, like `dotnet build`. Sync prints the `rules_csharp_proto` and `protobuf` module lines these targets need, as it does the NuGet lines. Libraries are public, so any
project can reference them as `ProjectReference` allows. Directories that already have a BUILD file are left
alone, so it's safe to run again after adding projects. A rerun also leaves the files sync wrote before,
and their modification times, as they were. `nowarn` keeps only the codes the project adds, not
the SDK's own, and `usings` leaves out the namespaces `implicit_usings` already adds for the target's `sdk`
but keeps the SDK's others, such as the Windows Forms ones. Anything it can't carry over, such as a source
file outside the workspace, a second target framework, a framework before `net5.0` such as
`netstandard2.0`, `EmbeddedResource` and `Content` items that aren't copied, `Content` and `None` items copied under another
path (`Link`, `LinkBase` or `TargetPath`), `Static` and `Alias` usings, a `Nullable` other than
`enable`, `disable`, `warnings` or `annotations`, a `Company` or other assembly info that differs
from what `generate_assembly_info` writes, is printed to add by hand. `Version` becomes `version`. A project with `GenerateAssemblyInfo` or
one of the `GenerateAssembly*Attribute` properties set to false gets `generate_assembly_info = False`, and one
without `Nullable` gets `nullable = "disable"` since that's how dotnet build compiles it. Package references,
including those from `Directory.Build.props`, become `@nuget//:<id>` deps. The ones the SDK adds itself don't.
When there are any and the workspace root has no `packages.lock.json`, sync writes one with the toolchain's
`dotnet restore`. When the lock exists but lacks a package a project references, such as one from a project
added later, sync restores it again on a copy, keeping the versions already locked, and replaces the lock
only when that restore succeeds. It never edits `MODULE.bazel`, so when that has no `nuget.from_lock` it prints the lines to
add:

```starlark
nuget = use_extension("@rules_csharp//csharp:extensions.bzl", "nuget")
nuget.from_lock(packages_lock_json = "//:packages.lock.json")
use_repo(nuget, "nuget")
```

`//:packages.lock.json` also needs a BUILD file at the workspace root, which can be empty. sync says so
when there is none.

[`examples/from_csproj`](examples/from_csproj) has a library and an app whose BUILD files sync wrote.

## Protobuf and gRPC

`csharp_proto_library` and `csharp_grpc_library` live in the separate `rules_csharp_proto` module,
so `rules_csharp` itself has no protobuf dependency. See [proto/README.md](proto/README.md) for setup.

## Remote execution

The rules build and test on a Remote Execution API server. Locally the compiles use the
persistent worker. Under remote execution each compile runs as a plain process on the remote
worker instead. The .NET SDK comes from the toolchain, so the remote worker needs no .NET install.

CI checks this on Linux with [NativeLink](https://github.com/TraceMachina/nativelink) 1.9.3,
one process with a scheduler, a CAS and a local worker, configured in
`.github/remote/nativelink.json5`. The Bazel flags are under `--config=remote_ci` in
[`.github/remote/remote.bazelrc`](.github/remote/remote.bazelrc). They send every spawn to the
remote worker, including `CSharpCompile`, `CSharpPublicRef` and `CSharpSatellite`, and turn off
`--remote_local_fallback`.

The job first deletes the runner's own .NET and checks that `dotnet` is gone. It then runs
`bazel test //...` in the root module, `examples/` and `proto/` and fails if Bazel reports any
local, sandboxed or worker spawn. Last it runs `bazel clean` and `bazel build //...` in the root
module and fails unless every spawn is a remote cache hit, which shows a clean build is served
entirely from the remote cache. Other servers will likely need their own
`--remote_default_exec_properties`, such as a `container-image`, which this setup leaves empty.

For local build times of a generated solution with Bazel and with `dotnet build`, see
[docs/dotnet_build_comparison.md](docs/dotnet_build_comparison.md), which `tools/bench/compare_dotnet_build.sh`
reproduces.

## Reference

- [Rules and providers](docs/defs.md): `csharp_library`, `csharp_binary`, `csharp_test`,
  `csharp_import` and the analyzer rules.
- [Module extensions](csharp/extensions.bzl): the `csharp` toolchain extension and the `nuget`
  extension for NuGet packages.
- [examples/](examples/): a minimal module that uses the rules.
