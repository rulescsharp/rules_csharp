"""Compilation rules for rules_csharp."""

load("@bazel_skylib//rules:common_settings.bzl", "BuildSettingInfo")
load("@dotnet_toolchains//:defs.bzl", "DEFAULT_TARGET_FRAMEWORK")
load(":common.bzl", "CSHARP_TOOLCHAIN", "TARGET_FRAMEWORKS", "TARGET_FRAMEWORK_DOC", "TARGET_FRAMEWORK_FLAG_ATTR", "assembly_copies", "base64", "csharp_toolchain", "target_framework_transition")
load(":providers.bzl", "CSharpAnalyzerInfo", "CSharpInfo")
load(":quirks.bzl", "QUIRKS")
load(":toolchain_impl.bzl", "SEALED_DOTNET_ENV")

_ASPNETCORE_APP = QUIRKS.aspnetcore_app.name

# Shared frameworks the toolchain ships reference assemblies for. Microsoft.NETCore.App is always referenced.
_SUPPORTED_FRAMEWORK_REFERENCES = [_ASPNETCORE_APP]

FRAMEWORK_REFERENCES_DOC = """Shared frameworks this target uses, the same as MSBuild `FrameworkReference` items. The only \
supported value is `"Microsoft.AspNetCore.App"`, since `Microsoft.NETCore.App` is always referenced. A target gets the framework's \
reference assemblies at compile time, and everything that depends on it gets them too, so an executable lists the \
framework in its runtimeconfig.json and the runtime loads it. `sdk = "Microsoft.NET.Sdk.Web"` implies \
`"Microsoft.AspNetCore.App"`."""

SDK_DOC = """Project SDK the target follows, the same as the `Sdk` of an MSBuild project. `Microsoft.NET.Sdk.Web` adds the \
ASP.NET Core implicit usings, references `Microsoft.AspNetCore.App` and, for an executable, turns on server garbage \
collection (MSBuild `ServerGarbageCollection`) in its runtimeconfig.json, which `runtime_config_options` can override. Other executables use workstation garbage \
collection and the default roll forward, which stays on their own .NET major version, like dotnet build. `Microsoft.NET.Sdk.Worker` adds the \
Microsoft.Extensions hosting usings and, as in MSBuild, no reference, so the target also needs \
`framework_references = ["Microsoft.AspNetCore.App"]` or the Microsoft.Extensions.Hosting NuGet package. `Microsoft.NET.Sdk.Razor` compiles `.razor` and `.cshtml` srcs like `Microsoft.NET.Sdk.Web`, as in a Razor class library (`dotnet new razorclasslib`), and adds nothing else, so the component types come from a package such as Microsoft.AspNetCore.Components.Web."""

SRCS_DOC = """Source files to compile: C# (`.cs`), Razor components (`.razor`) and Razor pages and views (`.cshtml`). \
Razor files compile with the SDK's Razor source generator, the same as `sdk = "Microsoft.NET.Sdk.Razor"` or `"Microsoft.NET.Sdk.Web"` in dotnet build, \
under the namespace of `output_assembly` and their path in the package. Like dotnet build, a web or Razor `csharp_binary` or \
`csharp_test` executable names each library or package it depends on that references MVC, directly or transitively, as an MVC application part, so `MapRazorPages` \
serves its pages. Scoped CSS and static web assets are not built."""

RESOURCES_DOC = """Files to embed in the assembly, the same as MSBuild `EmbeddedResource`, each mapped to its \
manifest resource name. An empty name defaults to `<output_assembly>.<file name>`. A `.resx` file is compiled to \
`.resources` first and its default name ends in `.resources`, so `new ResourceManager("<output_assembly>.Strings", \
assembly)` reads `Strings.resx`. Like dotnet build, a culture specific file such as `Strings.fr.resx` goes into the \
satellite assembly `fr/<output_assembly>.resources.dll` instead, named `<output_assembly>.Strings.fr.resources` by \
default, so that ResourceManager returns its strings for the `fr` culture. A name whose part before `.resx` is not a \
culture, such as `Strings.dev.resx`, stays in the main assembly. Only string entries are supported in `.resx` \
files, and an entry with a `type` or `mimetype` fails the build."""

GENERATE_ASSEMBLY_INFO_DOC = """Generate `AssemblyCompany`, `AssemblyConfiguration`, `AssemblyTitle`, `AssemblyProduct`, \
`AssemblyVersion`, `AssemblyFileVersion` and `AssemblyInformationalVersion` attributes, like MSBuild \
`GenerateAssemblyInfo`. Company, title and product are the assembly name, the configuration is `Release` under \
`-c opt` and `Debug` otherwise, and the three versions come from `version`. Set it to False to declare them in a \
source instead, for example one from a stamped genrule. A target that declares one of these attributes itself needs \
`generate_assembly_info = False`. The `TargetFramework` and `InternalsVisibleTo` attributes are generated either way."""

VERSION_DOC = """Version of the assembly, the same as MSBuild `Version`, for example `2.3.4` or `2.3.4-beta.1`. Like \
dotnet build, `AssemblyInformationalVersion` is this value, and `AssemblyVersion` and `AssemblyFileVersion` are its \
numeric part before `-` or `+` padded to four numbers, `2.3.4.0`. Used when `generate_assembly_info` is True."""

def _assembly_version(label, version):
    parts = version.split("-")[0].split("+")[0].split(".")
    if len(parts) > 4 or not all([p.isdigit() and int(p) <= 65534 for p in parts]):
        fail("%s: version \"%s\" must start with one to four numbers from 0 to 65534, such as 2.3.4 or 2.3.4-beta.1." % (label, version))
    return ".".join(parts + ["0"] * (4 - len(parts)))

OUTPUT_ASSEMBLY_DOC = """Name of the compiled assembly, the same as MSBuild `AssemblyName`. Defaults to the target \
name, or its last part when the name has a slash. It names the dll, pdb and reference assembly, and for executables \
the runtimeconfig.json and deps.json, and it is the default prefix of embedded resource names. The executable Bazel \
runs keeps the target name. Two assemblies with the same name can't load into one app, so an executable fails analysis \
when two of its assemblies share a name and one of them is built from sources."""

EDITORCONFIG_FILES_DOC = """`.editorconfig` and global analyzer config files passed to the compiler with \
`-analyzerconfig`, the same as MSBuild `EditorConfigFiles` items. Sections such as `[*.cs]` match source paths \
under the directory of the file, so keep a `.editorconfig` next to or above the sources it covers. Severity settings \
such as `dotnet_diagnostic.CS8618.severity = none` apply to compiler warnings and to the SDK's CA analyzers, which every \
target runs like dotnet build. Other analyzer rules take effect only when their package is in `plugins` or `deps`."""

ADDITIONAL_FILES_DOC = """Files that analyzers and source generators read, such as `BannedSymbols.txt`, `PublicAPI.Shipped.txt` or \
`stylecop.json`, passed to the compiler with `-additionalfile`, the same as MSBuild `AdditionalFiles` items. They are \
inputs of the compile, so an edit recompiles and a sandbox or remote executor sees them. This target only. \
Dependents don't get them."""

REFERENCE_ALIASES_DOC = """Extern aliases for targets in `deps`, the same as MSBuild `Aliases` on a `PackageReference` or `ProjectReference`. Each value is a comma separated list of alias names, and `global` keeps the reference in the global namespace too. For example `{"@nuget//:System.Collections.Immutable": "global,SCI"}` lets the sources write `extern alias SCI;`. The aliases apply to the target's own assemblies, not to those of its dependencies."""

ADDITIONAL_COMPILER_OPTIONS_DOC = """Extra `csc` tokens appended after the rule's own flags, the same as MSBuild \
`AdditionalOptions`. Each entry is one token such as `-checked+` or `-highentropyva-`. `$(location)` of a file in \
`additional_files` expands to its path, as in `-keyfile:$(location key.snk)`. Prefer the dedicated attributes \
(`defines`, `nowarn`, `langversion`, `warning_level`, `warn_as_error`) when they cover the flag. Empty entries and \
response files that start with `@` fail analysis."""

ALLOW_UNSAFE_BLOCKS_DOC = """Allows `unsafe` code, the same as MSBuild `AllowUnsafeBlocks`. Without it the compiler \
rejects any `unsafe` block or member with CS0227."""

GENERATE_DOCUMENTATION_FILE_DOC = """Writes the `///` comments to `<assembly>.xml` next to the dll, the same as MSBuild \
`GenerateDocumentationFile`. IDEs read that file to show the docs for anyone who references the assembly. Like \
MSBuild, the compiler then warns with CS1591 for each public member that has no `///` comment, which fails the build \
under `warn_as_error` unless `nowarn` lists it."""

ENABLE_REQUEST_DELEGATE_GENERATOR_DOC = """Runs the request delegate generator of the ASP.NET Core targeting pack, which \
writes the minimal API endpoints at compile time, the same as MSBuild `EnableRequestDelegateGenerator`. The SDK turns it \
on for apps with `PublishTrimmed` or `PublishAot`, and `sync --from-csproj` sets it from the project."""

ENABLE_CONFIGURATION_BINDING_GENERATOR_DOC = """Runs the configuration binding generator of the ASP.NET Core targeting \
pack or the Microsoft.Extensions.Configuration.Binder package, which writes the `Bind` and `Get` calls on configuration at compile time, the same as MSBuild \
`EnableConfigurationBindingGenerator`. The SDK turns it on for apps with `PublishTrimmed` or `PublishAot`, and \
`sync --from-csproj` sets it from the project."""

ENABLE_TRIM_ANALYZER_DOC = """Reports code that trimming can break, with the analyzers of the toolchain's \
Microsoft.NET.ILLink.Tasks pack, the same as MSBuild `EnableTrimAnalyzer`. The SDK turns it on for `PublishTrimmed`, \
`PublishAot` and `IsTrimmable`, and `sync --from-csproj` sets it from the project."""

ENFORCE_CODE_STYLE_IN_BUILD_DOC = """Runs the toolchain SDK's C# code style analyzers during the build, the same as MSBuild `EnforceCodeStyleInBuild`. Set the severity of each rule in `editorconfig_files`. `sync --from-csproj` sets it from the project."""

ENABLE_AOT_ANALYZER_DOC = """Reports code that native AOT can't compile, with the analyzers of the toolchain's \
Microsoft.NET.ILLink.Tasks pack, the same as MSBuild `EnableAotAnalyzer`. The SDK turns it on for `PublishAot` and \
`IsAotCompatible`, and `sync --from-csproj` sets it from the project."""

ENABLE_SINGLE_FILE_ANALYZER_DOC = """Reports code that breaks in a single-file app, with the analyzers of the \
toolchain's Microsoft.NET.ILLink.Tasks pack, the same as MSBuild `EnableSingleFileAnalyzer`. The SDK turns it on for \
`PublishSingleFile`, `PublishAot` and `IsAotCompatible`, and `sync --from-csproj` sets it from the project."""

PUBLISH_TRIMMED_DOC = """Compiles the target as part of a trimmed app, the same as MSBuild `PublishTrimmed`, which \
`PublishAot` turns on too. Like dotnet build, its compiles pass the analyzers of the toolchain's \
Microsoft.NET.ILLink.Tasks pack, with trim analysis off unless `enable_trim_analyzer` turns it on. \
`sync --from-csproj` sets both from the project."""

NULLABLE_DOC = """Nullable context, the same as MSBuild `Nullable`: `enable`, `disable`, `warnings` or `annotations`. \
The default `enable` matches the `dotnet new` templates. A project with no `<Nullable>` compiles with `disable`, so set \
`nullable = "disable"` for code that has not moved to nullable reference types."""

LANGVERSION_DOC = """C# language version, the same as MSBuild `LangVersion`, such as `13`, `latest` or `preview`. Unset, it is the default C# version of the target framework like dotnet build, so `net8.0` compiles as C# 12 and `net10.0` as C# 14, whichever SDK compiles. See [C# language versioning](https://learn.microsoft.com/dotnet/csharp/language-reference/language-versioning)."""

WARNING_LEVEL_DOC = """Compiler warning level, the same as MSBuild `WarningLevel`. The default `-1` uses the major \
version of the target framework like dotnet build, so `net10.0` compiles with `-warn:10` and reports the \
[warning waves](https://learn.microsoft.com/dotnet/csharp/language-reference/compiler-messages/warning-waves) \
up to .NET 10. Set `4` to report only the warnings from before warning waves. That drops only the newer CS \
warning waves. The SDK's CA rules still run, and each one is silenced with \
`dotnet_diagnostic.<id>.severity = none` in `editorconfig_files`."""

DEFINES_DOC = """Preprocessor symbols to define during compilation, the same as MSBuild `DefineConstants`. Every \
compilation mode except `-c opt` also defines `DEBUG` and `TRACE`, like the MSBuild Debug configuration. `-c opt` \
defines `TRACE` and `RELEASE` and turns on optimizations, like the Release configuration. Like dotnet build, every \
target also gets the symbols of its target framework: `NET`, `NETCOREAPP`, `NET<major>_0`, `NET5_0_OR_GREATER` up to \
`NET<major>_0_OR_GREATER`, and `NETCOREAPP1_0_OR_GREATER` up to `NETCOREAPP3_1_OR_GREATER`. So a `net8.0` target \
defines `NET8_0` and `NET8_0_OR_GREATER` but not `NET9_0_OR_GREATER`."""

INTERNALS_VISIBLE_TO_DOC = """Friend assembly names, the same as MSBuild `InternalsVisibleTo` items. Each friend compiles against a reference assembly that keeps internal members. Every other dependent compiles against a public reference assembly without them, so an internal edit only recompiles the friends."""

USINGS_DOC = """Namespaces imported into every source file, the same as MSBuild `<Using Include="..." />` items. \
Only namespaces work here, not the `Alias` or `Static` forms of those items. They are written as `global using` directives next to the implicit usings, and also when `implicit_usings = False`."""

DATA_DOC = """Files and targets needed at run time. Their files and runfiles join the runfiles of this target and of \
every executable that depends on it, along with the `content` of libraries it depends on."""

COPY_TO_OUTPUT_DOC = """Files mapped to paths in the app directory, the same as MSBuild items with `CopyToOutputDirectory` \
and a `Link` path. An empty path keeps the file name. On a library they land in the app directory of every \
`csharp_binary` and `csharp_test` that depends on it."""

def _package_relative_path(f):
    path = f.short_path
    if path.startswith("../"):
        path = path.split("/", 2)[2]
    package = f.owner.package
    return path[len(package) + 1:] if package else path

def own_content(ctx, dll = None):
    """Returns structs with the app directory `path`, the `file` and the owning `dll` of this target's own content and copy_to_output."""
    own = [struct(path = _package_relative_path(f), file = f, dll = dll) for f in getattr(ctx.files, "content", [])]
    for target, dest in getattr(ctx.attr, "copy_to_output", {}).items():
        own.extend([struct(path = dest or f.basename, file = f, dll = dll) for f in target.files.to_list()])
    return own

def _transitive_content(ctx, deps, dll = None):
    """Returns a depset of the own_content structs of this target and its deps."""
    return depset(own_content(ctx, dll), transitive = [
        # CSharpInfo from rules written before this field lacks it.
        dep[CSharpInfo].transitive_content
        for dep in deps
        if CSharpInfo in dep
    ])

def library_runfiles(ctx, deps):
    """Returns the runfiles of a target's data and of the targets it depends on.

    Args:
      ctx: The rule context.
      deps: Targets whose runfiles an executable needs alongside this target.

    Returns:
      A runfiles object.
    """
    data = getattr(ctx.attr, "data", [])
    return ctx.runfiles(files = getattr(ctx.files, "data", [])).merge_all(
        [t[DefaultInfo].default_runfiles for t in data] + [d[DefaultInfo].default_runfiles for d in deps],
    )

# Language subtags of the CLDR 49 "full" locales plus the qps pseudo locales. dotnet build accepts a culture the
# host ICU knows, and ICU is built from CLDR on every OS, so this list keeps the check hermetic.
_CULTURE_LANGUAGES = {lang: True for lang in """
ady af agq ak am ar as asa ast az ba bal bas be bem bez bg bgc bho blo bm bn bo br brx bs bua ca ccp ce ceb cgg
chr ckb cop cs csw cv cy da dav de dje doi dsb dua dyo dz ebu ee el en eo es et eu ewo fa ff fi fil fo fr fur fy
ga gaa gd gl gsw gu guz gv ha haw he hi hr hsb hu hy ia id ie ig ii is it ja jgo jmc jv ka kab kam kbd kde kea
kek kgp khq ki kk kkj kl kln km kn ko kok ks ksb ksf ksh ku kw kxv ky lag lb lg lij lkt lld lmo ln lo lrc lt lu
luo luy lv mai mas mer mfe mg mgh mgo mi mk ml mn mni mr ms mt mua my mzn naq nb nd nds ne nl nmg nn nnh no nqo
nso nus nyn oc om or os pa pcm pl pms prg ps pt qps qu quc raj rm rn ro rof ru rw rwk sa sah saq sat sbp sc scn
sd se seh ses sg shi shn si sk sl smn sn so sq sr st su suz sv sw syr szl ta te teo tg th ti tk tn to tok tr tt
twq tyv tzm ug uk ur uz vai vec vi vmw vun wae wo xh xnr xog yav yi yo yrl yue za zgh zh zu
""".strip().replace("\n", " ").split(" ")}

def _resx_culture(f):
    # The culture of Strings.fr.resx or Strings.zh-Hans.resx, or None for a name like Strings.dev.resx.
    parts = f.basename.split(".")
    if f.extension != "resx" or len(parts) < 3:
        return None
    tags = parts[-2].split("-")
    if tags[0].lower() not in _CULTURE_LANGUAGES:
        return None
    for tag in tags[1:]:
        if not tag or len(tag) > 8 or not tag.isalnum():
            return None
    return parts[-2]

def output_assembly(ctx):
    """Returns the assembly name a target compiles to.

    Args:
      ctx: The rule context.

    Returns:
      The assembly name, without an extension.
    """
    name = getattr(ctx.attr, "output_assembly", "")
    if not name:
        return ctx.label.name.rpartition("/")[2]
    if "/" in name or "\\" in name or name.lower().endswith((".dll", ".exe")):
        fail("output_assembly of {} is \"{}\". Use an assembly name without a directory or extension.".format(ctx.label, name))
    return name

_INTERCEPTORS_FEATURE = "features:interceptorsnamespaces="

def framework_references(ctx, deps):
    """Returns the shared frameworks a target and its dependencies use.

    Args:
      ctx: The rule context.
      deps: Targets whose CSharpInfo carries their own framework references.

    Returns:
      A depset of shared framework names.
    """
    own = []
    for name in getattr(ctx.attr, "framework_references", []):
        if name not in _SUPPORTED_FRAMEWORK_REFERENCES:
            fail("framework_references of {} lists \"{}\", which is not a shared framework the toolchain provides. Use one of: {}. Microsoft.NETCore.App is always referenced.".format(
                ctx.label,
                name,
                ", ".join(_SUPPORTED_FRAMEWORK_REFERENCES),
            ))
        own.append(name)
    sdk = QUIRKS.sdks.get(getattr(ctx.attr, "sdk", ""))
    if sdk:
        own.extend(sdk.framework_references)

    # CSharpInfo created by an older rules_csharp has no framework_references field.
    transitive = [dep[CSharpInfo].framework_references for dep in deps if CSharpInfo in dep]
    return depset(own, transitive = [d for d in transitive if d])

def _add_flags(args, flags):
    """Adds csc flags, where a (format, File) pair stays a File so Bazel can map its path."""
    for flag in flags:
        if type(flag) == "tuple":
            args.add(flag[1], format = flag[0])
        else:
            args.add(flag)

def _dirname(f):
    return f.dirname

def _net_version(tfm):
    """Returns (major, minor) for netX.Y monikers and None for others such as netstandard2.0."""
    parts = tfm.removeprefix("net").split(".")
    if not tfm.startswith("net") or len(parts) != 2 or not parts[0].isdigit() or not parts[1].isdigit():
        return None
    return (int(parts[0]), int(parts[1]))

def _expand_option(ctx, opt):
    """Expands $(location) of additional_files in a csc option.

    A path that ends the option goes in as a File, so path mapping strips a generated file's configuration.
    """
    if "$(" not in opt:
        return opt
    expanded = ctx.expand_location(opt, getattr(ctx.attr, "additional_files", []))
    for f in sorted(getattr(ctx.files, "additional_files", []), key = lambda f: -len(f.path)):
        if expanded.endswith(f.path):
            return (expanded.removesuffix(f.path).replace("%", "%%") + "%s", f)
    return expanded

def compile(ctx, srcs, deps = [], exports = [], target_framework = "", is_analyzer = False):
    """Compiles C# sources into an assembly, the same way csharp_library does.

    The rule calling this needs `toolchains = csharp_common.toolchains` and the attributes in
    `csharp_common.attrs`. These attributes change the compile when the rule has one of that name,
    so give an unrelated attribute another name: `additional_compiler_options`, `additional_files`,
    `allow_unsafe_blocks`, `content`, `copy_to_output`, `data`, `defines`, `editorconfig_files`,
    `framework_references`, `generate_assembly_info`, `generate_documentation_file`, `implicit_usings`,
    `internals_visible_to`, `langversion`, `native_libs`, `nowarn`, `nullable`, `output_assembly`, `plugins`, `resources`,
    `sdk`, `target_type`, `usings`, `version`, `warn_as_error` and `warning_level`. They take the values and meaning of
    the csharp_library attributes of the same name. Coverage instruments the files of the rule's own
    `srcs` attribute, so sources made in the rule are not instrumented.

    Args:
      ctx: rule context.
      srcs: list of .cs Files, or directories of them.
      deps: list of targets with CSharpInfo or CSharpAnalyzerInfo to compile against.
      exports: list of targets with CSharpInfo whose references pass on to dependents.
      target_framework: target framework moniker. Empty uses the toolchain's.
      is_analyzer: compiles a Roslyn analyzer or source generator. The result also has a
        CSharpAnalyzerInfo with the assembly, so it works in `plugins`.

    Returns:
      A list of providers for the rule to return. The first is the CSharpInfo and the second the DefaultInfo.
    """
    return compile_assembly(ctx, srcs, deps, exports, target_framework, is_analyzer = is_analyzer)

# The proto rules in this repo and released rules_csharp_proto versions load this.
def compile_impl(ctx, is_analyzer = False, extra_srcs = [], out_dir = ""):
    return compile_assembly(ctx, ctx.files.srcs, ctx.attr.deps, getattr(ctx.attr, "exports", []), getattr(ctx.attr, "target_framework", ""), is_analyzer = is_analyzer, out_dir = out_dir, extra_srcs = extra_srcs)

def _razor_properties(assembly, major, sdk_version):
    """Returns the build properties the Razor generator reads, as the SDK's Razor targets set them.

    Its Sdk.Razor.CurrentVersion.targets maps each target framework to the same RazorLangVersion, except that SDKs
    before 11 stop at 9.0, so they map net10.0 to 9.0.
    """
    sdk_major = int(sdk_version.split(".")[0])
    razor_major = major if sdk_major >= 11 else min(major, 9)
    return "build_property.RootNamespace = %s\nbuild_property.RazorLangVersion = %d.0\n" % (assembly, razor_major)

NUGET_PACKAGE_DOC = "The NuGet package this target comes from, as `<id>/<version>`. NuGet package repositories set it, so a compile can settle a file that the package and a targeting pack both ship from the pack's PackageOverrides.txt, like dotnet build."

def _nuget_packages(infos, files = [], package = ""):
    """Returns the depset of NuGet package origins of `infos` (CSharpInfo or CSharpAnalyzerInfo values), plus those of `files` from `package`."""
    id, _, version = package.partition("/")
    return depset(
        [struct(file = f, id = id, version = version) for f in files] if id and version else [],
        transitive = [getattr(info, "nuget_packages", depset()) for info in infos],
    )

def _nuget_version(version):
    # NuGet orders versions by up to four numbers, then prerelease labels, where a release beats any prerelease,
    # letters beat numbers and case doesn't matter. Build metadata after + doesn't count.
    core, _, pre = version.split("+")[0].partition("-")
    numbers = [int(n) for n in core.split(".")[:4] if n.isdigit()]
    labels = [(0, int(l), "") if l.isdigit() else (1, 0, l.lower()) for l in pre.split(".")] if pre else []  # buildifier: disable=confusing-name
    return (numbers + [0, 0, 0, 0])[:4], not pre, labels

def _settle_pack_clashes(ctx, files, pack_files, origins, overrides):
    """Drops the files a targeting pack and a NuGet package both ship, the way dotnet build settles them.

    The pack's copy wins when the pack's PackageOverrides.txt lists the package at its version or newer, else the
    package's copy wins. Two other files with one name fail analysis, unless both are prebuilt, where the first in
    dependency order stays like the runtime copies of ADR-0009.

    Args:
      ctx: The rule context.
      files: Reference or analyzer Files, pack files first.
      pack_files: Dict of the targeting pack Files.
      origins: Dict of NuGet package origin structs by File.
      overrides: Dict of lowercased package id to the newest version the pack replaces.

    Returns:
      The Files to keep.
    """
    by_name = {}
    for f in files:
        by_name.setdefault(f.basename.lower(), []).append(f)
    dropped = {}
    for _, same in by_name.items():
        if len(same) < 2:
            continue
        packs = [f for f in same if f in pack_files]
        rest = [f for f in same if f not in pack_files]
        for f in rest:
            origin = origins.get(f)
            if packs and origin:
                override = overrides.get(origin.id.lower())
                if override != None and _nuget_version(override) >= _nuget_version(origin.version):
                    dropped[f] = True
                else:
                    for p in packs:
                        dropped[p] = True

        # The same prebuilt dll can arrive through two configurations, such as a library built for two frameworks.
        kept = {f: True for f in same if f not in dropped}.keys()
        for first, f in zip(kept, kept[1:]):
            if not (first.is_source and f.is_source) and first.owner != f.owner:
                fail("{} passes two files named {}, {} from {} and {} from {}. Remove one of them from deps or plugins.".format(
                    ctx.label,
                    f.basename,
                    first.path,
                    first.owner,
                    f.path,
                    f.owner,
                ))
            dropped[f] = True
    return [f for f in files if f not in dropped]

def _application_parts_mapping(a):
    return ["implementation=" + ref.path + "\t" + a.runtime_dll.path for ref in a.compile_refs]

def compile_assembly(ctx, srcs, deps, exports, target_framework, is_analyzer = False, out_dir = "", extra_srcs = [], target_type = None, application_parts_tool = None):
    """Implements compile, with the output directory, the sources that go after the synthesized ones and a target_type that overrides the attribute."""
    toolchain = csharp_toolchain(ctx)
    razor_srcs = [s for s in srcs if s.extension in ("razor", "cshtml")]
    srcs = [s for s in srcs if s.extension not in ("razor", "cshtml")]
    if razor_srcs:
        razor_sdks = [name for name, sdk in sorted(QUIRKS.sdks.items()) if sdk.razor]
        if getattr(ctx.attr, "sdk", "") not in razor_sdks:
            fail("%s: Razor srcs (%s) need sdk = %s, which bring the Razor source generator, the same as dotnet build." % (ctx.label, razor_srcs[0].basename, " or ".join(['"%s"' % name for name in razor_sdks])))
        if not toolchain.razor_generator.to_list() or not toolchain.sdk_version:
            fail("%s: Razor srcs need a C# toolchain with razor_generator and sdk_version, which this toolchain lacks." % ctx.label)

    assembly = output_assembly(ctx)
    inherited_framework = ctx.attr._target_framework_flag[BuildSettingInfo].value
    if not out_dir and not is_analyzer and not target_framework and inherited_framework != DEFAULT_TARGET_FRAMEWORK:
        # A library that follows its dependent's framework can be built for two frameworks in one app,
        # like bin/<tfm> in dotnet build. A directory per framework keeps both copies at their own
        # runfiles paths.
        out_dir = ctx.label.name + "_" + inherited_framework + "/"
    elif assembly != ctx.label.name and not out_dir:
        # Keeps two libraries in one package from writing the same file.
        out_dir = ctx.label.name + "_/"
    out_dll = ctx.actions.declare_file(out_dir + assembly + ".dll")
    refout_dll = ctx.actions.declare_file(out_dir + assembly + ".ref.dll")
    pdb = ctx.actions.declare_file(out_dir + assembly + ".pdb")
    xml_doc = ctx.actions.declare_file(out_dir + assembly + ".xml") if getattr(ctx.attr, "generate_documentation_file", False) else None

    direct_deps_and_exports = list(deps) + list(exports)

    # Transitive compile references from deps and exports (preorder)
    transitive_compile_depsets = []
    for dep in direct_deps_and_exports:
        if CSharpInfo in dep:
            transitive_compile_depsets.append(dep[CSharpInfo].transitive_compile_refs)

    # Analyzers from plugins and deps. The targeting pack ones go first once the frameworks are known.
    plugins = list(getattr(ctx.attr, "plugins", []))
    analyzer_depsets = []
    for plugin in plugins:
        if CSharpAnalyzerInfo in plugin:
            analyzer_depsets.append(plugin[CSharpAnalyzerInfo].analyzers)
    for dep in deps:
        if CSharpAnalyzerInfo in dep:
            analyzer_depsets.append(dep[CSharpAnalyzerInfo].analyzers)

    frameworks = framework_references(ctx, direct_deps_and_exports)

    # What this compile reads from the rule, which the csharp_ide aspect describes. The output type follows the
    # rule's target_type, since a target_type passed in only adds an entry point that an IDE build gets from the
    # package's MSBuild targets.
    compilation_fields = dict(
        sources = [f for f in srcs if f.is_source],
        generated_sources = [f for f in srcs if not f.is_source],
        razor_sources = razor_srcs,
        output_type = "Exe" if getattr(ctx.attr, "target_type", "library") == "exe" else "Library",
        output_assembly = assembly,
        sdk = getattr(ctx.attr, "sdk", QUIRKS.default_sdk),
        defines = list(getattr(ctx.attr, "defines", [])),
        langversion = getattr(ctx.attr, "langversion", ""),
        nullable = getattr(ctx.attr, "nullable", "") or "enable",
        implicit_usings = getattr(ctx.attr, "implicit_usings", True),
        usings = list(getattr(ctx.attr, "usings", [])),
        allow_unsafe_blocks = getattr(ctx.attr, "allow_unsafe_blocks", False),
        enable_request_delegate_generator = getattr(ctx.attr, "enable_request_delegate_generator", False),
        enable_configuration_binding_generator = getattr(ctx.attr, "enable_configuration_binding_generator", False),
        enforce_code_style_in_build = getattr(ctx.attr, QUIRKS.code_style_analyzers.attribute, False),
        generate_assembly_info = getattr(ctx.attr, "generate_assembly_info", True),
        version = getattr(ctx.attr, "version", "1.0.0"),
        warning_level = getattr(ctx.attr, "warning_level", -1),
        warn_as_error = getattr(ctx.attr, "warn_as_error", False),
        nowarn = list(getattr(ctx.attr, "nowarn", [])),
        framework_references = frameworks.to_list(),
        analyzers = depset(transitive = analyzer_depsets).to_list(),
        runtime_config_options = dict(getattr(ctx.attr, "runtime_config_options", {})),
    )
    compilation = struct(**compilation_fields)

    # Flags shared by the compile and the public reference assembly actions
    args = []
    target_type = target_type or getattr(ctx.attr, "target_type", "library")
    args.append("-target:" + target_type)

    # Unconditional architectural invariant flags
    args.append("-noconfig")
    args.append("-nostdlib+")
    args.append("-deterministic+")
    args.append("-utf8output")
    args.append("-nologo")
    args.append("-debug:portable")
    args.append("-highentropyva+")
    args.append("-nullable:" + compilation.nullable)

    # Language and diagnostic invariant flags
    # MSBuild always turns off these assembly version unification warnings.
    args.append("-nowarn:1701,1702")
    if compilation.warn_as_error:
        args.append("-warnaserror+")
    if compilation.allow_unsafe_blocks:
        args.append("-unsafe+")

    # -c opt is the MSBuild Release configuration, every other mode is Debug.
    if ctx.var["COMPILATION_MODE"] == "opt":
        args.append("-optimize+")
        args.append("-define:TRACE;RELEASE")
    else:
        args.append("-define:DEBUG;TRACE")

    # The implicit target framework symbols dotnet build defines, such as NET8_0 and NET8_0_OR_GREATER.
    target_framework = target_framework or toolchain.target_framework
    framework_version = target_framework.removeprefix("net")
    major = int(framework_version.split(".")[0])

    # csc would only report CS1705 here, the same mismatch dotnet restore reports as NU1201.
    for dep in direct_deps_and_exports:
        dep_framework = dep[CSharpInfo].target_framework if CSharpInfo in dep else ""
        dep_version = _net_version(dep_framework)
        if dep_version and dep_version > _net_version(target_framework):
            fail("""{} targets {} but depends on {}, which targets {}. Lower target_framework on {} or \
leave it unset so it follows the targets that depend on it.""".format(ctx.label, target_framework, dep.label, dep_framework, dep.label))
    args.append("-define:" + ";".join(
        ["NET", "NET%d_0" % major, "NETCOREAPP"] +
        ["NET%d_0_OR_GREATER" % v for v in range(5, major + 1)] +
        ["NETCOREAPP%s_OR_GREATER" % v for v in ["1_0", "1_1", "2_0", "2_1", "2_2", "3_0", "3_1"]],
    ))

    # dotnet build sets WarningLevel to the target framework major version, so net10.0 gets every
    # warning wave through .NET 10.
    args.append("-warn:%d" % (major if compilation.warning_level < 0 else compilation.warning_level))

    # The SDK always makes NU1605 an error, and from net7.0 on the BinaryFormatter obsoletion SYSLIB0011 too.
    args.append("-warnaserror+:NU1605,SYSLIB0011" if major >= 7 else "-warnaserror+:NU1605")

    # dotnet build picks the C# version from the target framework, so the newest compiler doesn't move
    # an older framework to a language its runtime may not support. net5.0 through net11.0 map to C# major + 4.
    args.append("-langversion:" + (compilation.langversion or str(major + 4)))

    for d in compilation.defines:
        args.append("-define:" + d)
    for nw in compilation.nowarn:
        args.append("-nowarn:" + nw)

    # csc keeps only the last -features:InterceptorsNamespaces=, so the packages' namespaces and the user's
    # go into one flag.
    # https://github.com/dotnet/roslyn/blob/9d42b6a3daa5f222206978ef2bd59ebd14d3926b/src/Compilers/Core/Portable/InternalUtilities/CompilerOptionParseUtilities.cs#L66
    interceptors_namespaces = []
    for dep in direct_deps_and_exports:
        if CSharpInfo in dep:
            for ns in dep[CSharpInfo].interceptors_namespaces.to_list():
                if ns not in interceptors_namespaces:
                    interceptors_namespaces.append(ns)
    for opt in getattr(ctx.attr, "additional_compiler_options", []):
        if not opt:
            fail("additional_compiler_options of {} has an empty entry. Pass one csc token per entry.".format(ctx.label))
        if opt.startswith("@"):
            fail("additional_compiler_options of {} lists \"{}\". Response files are not allowed. Pass one csc token per entry.".format(ctx.label, opt))
        if opt[1:].lower().startswith(_INTERCEPTORS_FEATURE) and opt[0] in "-/":
            for ns in opt[1 + len(_INTERCEPTORS_FEATURE):].split(";"):
                if ns and ns not in interceptors_namespaces:
                    interceptors_namespaces.append(ns)
            continue
        args.append(_expand_option(ctx, opt))

    sdk_flavor = compilation.sdk
    sdk_quirks = QUIRKS.sdks.get(sdk_flavor, QUIRKS.sdks[QUIRKS.default_sdk])
    uses_aspnetcore = _ASPNETCORE_APP in compilation.framework_references
    aspnet_depsets = []
    if uses_aspnetcore and toolchain.aspnetcore_ref_pack:
        aspnet_depsets.append(toolchain.aspnetcore_ref_pack)

    # dotnet build runs the generators of every targeting pack the project references.
    pack_analyzers = [toolchain.ref_pack_analyzers]
    if uses_aspnetcore:
        pack_analyzers.append(toolchain.aspnetcore_ref_pack_analyzers)

    # Generators the SDK leaves off unless the project turns them on, and the namespaces they intercept in.
    off_generators = {}
    for name, generator in QUIRKS.off_by_default_generators.generators.items():
        if not getattr(ctx.attr, name, False):
            off_generators[generator.dll] = True
        elif generator.namespace not in interceptors_namespaces:
            interceptors_namespaces.append(generator.namespace)

    validation = QUIRKS.validation_interceptors
    if major >= validation.since and validation.namespace not in interceptors_namespaces:
        interceptors_namespaces.append(validation.namespace)
    if interceptors_namespaces:
        args.append("-features:InterceptorsNamespaces=" + ";".join(interceptors_namespaces))

    # Packages such as Microsoft.Extensions.Logging.Abstractions ship a pack generator too, and csc fails with CS0102
    # when both copies run, so the clash is settled below.
    analyzers_depset = depset(transitive = pack_analyzers + analyzer_depsets)

    # References and analyzers a targeting pack and a NuGet package both ship, settled like dotnet build from the
    # pack's PackageOverrides.txt. The ASP.NET Core pack only counts for a target that uses it.
    overrides = dict(toolchain.package_overrides.netcore)
    pack_refs = toolchain.ref_pack.to_list()
    if uses_aspnetcore and toolchain.aspnetcore_ref_pack:
        overrides.update(toolchain.package_overrides.aspnetcore)
        pack_refs += toolchain.aspnetcore_ref_pack.to_list()
    pack_names = {f: True for f in pack_refs}
    pack_analyzer_names = {f: True for f in depset(transitive = pack_analyzers).to_list()}

    # Dependency compile references. A library that names this assembly in internals_visible_to gives it the
    # reference assembly with internals in place of the public one every other dependent compiles against.
    friend_refs = depset(transitive = [
        dep[CSharpInfo].friend_refs
        for dep in direct_deps_and_exports
        if CSharpInfo in dep
    ])
    internal_refs = {
        f.public: f.internal
        for f in friend_refs.to_list()
        if assembly.lower() in f.friends
    }

    # Only the copy of a library built for two frameworks that the app also loads.
    dep_assemblies = depset(order = "preorder", transitive = [
        dep[CSharpInfo].transitive_assemblies
        for dep in direct_deps_and_exports
        if CSharpInfo in dep
    ])
    dropped = assembly_copies(dep_assemblies, target_framework).dropped
    dep_compile_refs = [
        ref
        for ref in depset(transitive = transitive_compile_depsets, order = "preorder").to_list()
        if ref not in dropped
    ]
    ref_aliases = {}

    # By label, since a rule can wrap deps in an aspect and then the Target keys differ.
    deps_by_label = {dep.label: dep for dep in direct_deps_and_exports}
    for key, names in getattr(ctx.attr, "reference_aliases", {}).items():
        target = deps_by_label.get(key.label)
        if not target or CSharpInfo not in target:
            fail("reference_aliases of {} names {}, which is not a C# target in deps.".format(ctx.label, key.label))
        aliases = [n.strip() for n in names.split(",")]
        for alias in aliases:
            if not alias or alias[0].isdigit() or not alias.replace("_", "a").isalnum() or len([a for a in aliases if a == alias]) > 1:
                fail("reference_aliases of {} gives {} the alias '{}', which is empty, repeated or not a C# identifier.".format(ctx.label, target.label, alias))
        if not target[CSharpInfo].compile_refs:
            fail("reference_aliases of {} names {}, which has no reference assembly to alias.".format(ctx.label, target.label))
        for ref in target[CSharpInfo].compile_refs:
            ref_aliases[ref] = aliases
    ref_origins = {}
    for o in _nuget_packages([dep[CSharpInfo] for dep in direct_deps_and_exports if CSharpInfo in dep]).to_list():
        ref_origins.setdefault(o.file, o)
    settled_refs = _settle_pack_clashes(ctx, pack_refs + dep_compile_refs, pack_names, ref_origins, overrides)
    settled_set = {f: True for f in settled_refs}
    dep_compile_refs = [f for f in dep_compile_refs if f in settled_set]
    pack_refs = [f for f in settled_refs if f in pack_names]

    # Toolchain reference assemblies
    for ref in pack_refs:
        args.append(("-reference:%s", ref))

    all_compile_refs = [internal_refs.get(ref, ref) for ref in dep_compile_refs]
    for ref, compile_ref in zip(dep_compile_refs, all_compile_refs):
        for alias in ref_aliases.get(ref, ["global"]):
            args.append(("-reference:%s", compile_ref) if alias == "global" else ("-reference:" + alias + "=%s", compile_ref))
    reference_aliases = {compile_ref: ",".join(ref_aliases[ref]) for ref, compile_ref in zip(dep_compile_refs, all_compile_refs) if ref in ref_aliases}

    # Analyzers. dotnet build adds the SDK's CA analyzers and the AnalysisLevel config of the target framework,
    # unless the Microsoft.CodeAnalysis.NetAnalyzers package already brings its own copy. A package that ships
    # buildTransitive/config also turns the SDK's config off, and its targets add the config of that level from the
    # package, or none when it lacks that level. A package without them, like 10.0.100, leaves the SDK's config on.
    all_analyzers = [a for a in analyzers_depset.to_list() if a.basename not in off_generators]
    analyzer_origins = {}
    for o in _nuget_packages([dep[CSharpAnalyzerInfo] for dep in plugins + list(deps) if CSharpAnalyzerInfo in dep]).to_list():
        analyzer_origins.setdefault(o.file, o)
    all_analyzers = _settle_pack_clashes(ctx, all_analyzers, pack_analyzer_names, analyzer_origins, overrides)
    analyzers_depset = depset(all_analyzers)
    analyzers = [a for a in all_analyzers if a.extension != "globalconfig"]

    # Global configs a package's targets add as EditorConfigFiles, apart from the AnalysisLevel ones.
    package_configs = [a for a in all_analyzers if a.extension == "globalconfig" and not a.basename.startswith("analysislevel_")]
    analysis_level_configs = toolchain.analysis_level_configs
    net_analyzers = toolchain.net_analyzers
    package_names = {a.basename: True for a in analyzers}
    if [dll for dll in QUIRKS.net_analyzers.dlls if dll in package_names]:
        # The SDK drops its copy of each analyzer dll the package supplies, matched by file name. The package keeps
        # Microsoft.CodeAnalysis.NetAnalyzers.dll in analyzers/dotnet and the C# one in analyzers/dotnet/cs, so
        # a package may bring only one of them.
        net_analyzers = depset([a for a in net_analyzers.to_list() if a.basename not in package_names])
        analysis_level_configs = {a.basename: a for a in all_analyzers if a.extension == "globalconfig" and a.basename.startswith("analysislevel_")} or analysis_level_configs
    analysis_level_config = analysis_level_configs.get("analysislevel_%d_default.globalconfig" % major)
    razor_generator = toolchain.razor_generator.to_list() if sdk_quirks.razor and toolchain.sdk_version else []
    web_analyzers = toolchain.web_analyzers.to_list() if sdk_quirks.web_analyzers else []

    # The ILLink analyzers, which dotnet build passes to a trimmed app or once trim, AOT or single-file analysis is on,
    # with the properties they read.
    illink = QUIRKS.illink_analyzers
    illink_values = {prop: "true" if getattr(ctx.attr, name, False) else "" for name, prop in illink.attributes.items()}
    trimmed = getattr(ctx.attr, illink.publish_trimmed.attribute, False)
    if trimmed and not illink_values[illink.publish_trimmed.turns_on]:
        illink_values[illink.publish_trimmed.turns_on] = "false"
    trim_analyzers = []
    illink_properties = ""
    if trimmed or "true" in illink_values.values():
        trim_analyzers = toolchain.trim_analyzers.to_list()
        if not trim_analyzers:
            fail("""{} needs the ILLink analyzers, but the C# toolchain for {} has no ILLink pack. Pin its \
microsoft.net.illink.tasks.<version>.nupkg in sdk_checksums on the csharp.toolchain tag.""".format(ctx.label, target_framework))
        visible = illink.compiler_visible_properties + [p for since, props in illink.since.items() if major >= since for p in props]
        illink_properties = "".join(["build_property.%s = %s\n" % (p, illink_values.get(p, "")) for p in visible])
    code_style = QUIRKS.code_style_analyzers
    code_style_analyzers = depset()
    code_style_properties = ""
    if getattr(ctx.attr, code_style.attribute, False):
        code_style_analyzers = toolchain.code_style_analyzers
        if not code_style_analyzers:
            fail("{} sets {}, but the C# toolchain for {} has no code style analyzers. Set code_style_analyzers on the toolchain.".format(
                ctx.label,
                code_style.attribute,
                target_framework,
            ))
        style_level, style_severity = code_style.compiler_visible_properties
        code_style_properties = "build_property.%s = %s\nbuild_property.%s = \n" % (style_level, framework_version, style_severity)

    for analyzer in net_analyzers.to_list() + web_analyzers + razor_generator + trim_analyzers + code_style_analyzers.to_list() + analyzers:
        args.append(("-analyzer:%s", analyzer))
    if analysis_level_config:
        args.append(("-analyzerconfig:%s", analysis_level_config))
    for f in package_configs:
        args.append(("-analyzerconfig:%s", f))

    # The build properties dotnet build gives analyzers, such as the platforms CA1416 checks calls against.
    global_configs = [analysis_level_config] if analysis_level_config else []
    if analyzers or net_analyzers.to_list() or web_analyzers or razor_generator or trim_analyzers or code_style_analyzers or razor_srcs:
        build_properties = ctx.actions.declare_file(ctx.label.name + ".GeneratedMSBuildEditorConfig.editorconfig")
        ctx.actions.write(build_properties, "is_global = true\n" + illink_properties + """build_property.TargetFramework = {tfm}
build_property.TargetFrameworkIdentifier = .NETCoreApp
build_property.TargetFrameworkVersion = v{version}
build_property._SupportedPlatformList = Linux,macOS,Windows
""".format(tfm = target_framework, version = framework_version) + (_razor_properties(assembly, major, toolchain.sdk_version) if razor_generator else "") + code_style_properties)
        args.append(("--razor-config=%s" if razor_srcs else "-analyzerconfig:%s", build_properties))
        global_configs.append(build_properties)

    editorconfig_files = getattr(ctx.files, "editorconfig_files", [])
    for f in editorconfig_files:
        args.append(("-analyzerconfig:%s", f))

    user_additional_files = getattr(ctx.files, "additional_files", [])
    additional_args = [("-additionalfile:%s", f) for f in user_additional_files]
    razor_target_paths = []
    for f in razor_srcs:
        # The path in the owner's package, also for a file in an external repo, whose short_path starts with ../<repo>/.
        rel = f.path.removeprefix(f.root.path + "/") if f.root.path else f.path
        rel = rel.removeprefix(f.owner.workspace_root + "/") if f.owner.workspace_root else rel
        rel = rel.removeprefix(f.owner.package + "/") if f.owner.package else rel
        razor_target_paths.append(rel)

        # The worker adds the file's TargetPath to the build properties under its absolute path, like dotnet build.
        additional_args += [("-additionalfile:%s", f), "--razor-target-path=" + base64(rel)]
    additional_files = user_additional_files + razor_srcs

    if razor_generator and major >= 10:
        # Sdk.Razor.CurrentVersion.targets turns on the Roslyn tokenizer for net10.0 and later.
        args.append("-features:use-roslyn-tokenizer=true")
    args.extend(additional_args)

    # Synthesized GlobalUsings
    synthesized_srcs = []
    embedded_validation = QUIRKS.razor_embedded_validation
    embed_validation = sdk_quirks.razor and major >= embedded_validation.since and bool([f for f in razor_srcs if f.extension == "razor"])
    if embed_validation:
        for name, content in embedded_validation.sources.items():
            f = ctx.actions.declare_file(ctx.label.name + "_razor/" + name)
            ctx.actions.write(output = f, content = content)
            synthesized_srcs.append(f)
    namespaces = []
    if compilation.implicit_usings:
        namespaces = list(QUIRKS.implicit_usings.namespaces)
        for since, added in sorted(QUIRKS.implicit_usings.since.items()):
            if major >= since:
                namespaces.extend(added)
        for ns in sdk_quirks.implicit_usings:
            if ns not in namespaces:
                namespaces.append(ns)
        if sdk_quirks.hosting_reference and not uses_aspnetcore and not [
            ref
            for ref in all_compile_refs
            if ref.basename.startswith(sdk_quirks.hosting_reference)
        ]:
            # The Worker SDK adds no reference for these usings. MSBuild projects get one from a package.
            fail("""{} uses sdk = "{}", whose implicit usings need the Microsoft.Extensions \
hosting assemblies. Add framework_references = ["{}"], depend on the Microsoft.Extensions.Hosting NuGet package, or set \
implicit_usings = False.""".format(ctx.label, sdk_flavor, _ASPNETCORE_APP))
    namespaces = list(namespaces)
    for ns in compilation.usings:
        if not ns or " " in ns or "=" in ns:
            fail('{}: usings entry "{}" is not a namespace. Only plain namespaces such as "System.Text" work, not the Alias or Static forms.'.format(ctx.label, ns))

        # MSBuild collapses repeated <Using> items, and a repeated global using is CS0105.
        if ns not in namespaces:
            namespaces.append(ns)
    if embed_validation and embedded_validation.global_using not in namespaces:
        namespaces.append(embedded_validation.global_using)
    if namespaces:
        global_usings_file = ctx.actions.declare_file(ctx.label.name + ".GlobalUsings.g.cs")
        ctx.actions.write(
            output = global_usings_file,
            content = "// <auto-generated/>\n" + "\n".join(["global using global::" + ns + ";" for ns in namespaces]) + "\n",
        )
        synthesized_srcs.append(global_usings_file)

    # dotnet build writes this attribute to <name>.RazorAssemblyInfo.cs when there are .cshtml files, so MVC and
    # Razor Pages find the compiled views and pages.
    if [f for f in razor_srcs if f.extension == "cshtml"]:
        razor_info_file = ctx.actions.declare_file(ctx.label.name + ".RazorAssemblyInfo.cs")
        ctx.actions.write(razor_info_file, '[assembly: global::Microsoft.AspNetCore.Mvc.ApplicationParts.ProvideApplicationPartFactoryAttribute("Microsoft.AspNetCore.Mvc.ApplicationParts.ConsolidatedAssemblyApplicationPartFactory, Microsoft.AspNetCore.Mvc.Razor")]\n')
        synthesized_srcs.append(razor_info_file)

    # Synthesized AssemblyInfo. Like MSBuild, the TargetFramework attribute is always there, since vstest
    # reads it to pick the testhost and takes an assembly without it for netcoreapp1.0, which runs as x64 on Apple silicon.
    info_lines = [
        "// <auto-generated/>",
        "[assembly: global::System.Runtime.Versioning.TargetFramework(\".NETCoreApp,Version=v%s\", FrameworkDisplayName = \".NET %s\")]" % (framework_version, framework_version),
        # The canonical repository of this target, so Runfiles can map apparent repo names the way this repo sees them.
        "[assembly: global::System.Reflection.AssemblyMetadata(\"Bazel.Repository\", \"%s\")]" % ctx.label.repo_name,
    ]
    internals_visible_to = getattr(ctx.attr, "internals_visible_to", [])
    if compilation.generate_assembly_info:
        numeric_version = _assembly_version(ctx.label, compilation.version)
        info_lines += [
            "[assembly: global::System.Reflection.AssemblyCompany(\"%s\")]" % assembly,
            "[assembly: global::System.Reflection.AssemblyConfiguration(\"%s\")]" % ("Release" if ctx.var["COMPILATION_MODE"] == "opt" else "Debug"),
            "[assembly: global::System.Reflection.AssemblyTitle(\"%s\")]" % assembly,
            "[assembly: global::System.Reflection.AssemblyProduct(\"%s\")]" % assembly,
            "[assembly: global::System.Reflection.AssemblyVersion(\"%s\")]" % numeric_version,
            "[assembly: global::System.Reflection.AssemblyFileVersion(\"%s\")]" % numeric_version,
            "[assembly: global::System.Reflection.AssemblyInformationalVersion(\"%s\")]" % compilation.version.replace("\\", "\\\\").replace("\"", "\\\""),
        ]
    public_info_lines = list(info_lines)
    for friend in internals_visible_to:
        info_lines.append("[assembly: global::System.Runtime.CompilerServices.InternalsVisibleTo(\"%s\")]" % friend)
    assembly_info_file = ctx.actions.declare_file(ctx.label.name + ".AssemblyInfo.g.cs")
    ctx.actions.write(
        output = assembly_info_file,
        content = "\n".join(info_lines) + "\n",
    )

    # Resources. Like dotnet build, a culture specific .resx such as Strings.fr.resx goes into the satellite
    # assembly fr/<assembly>.resources.dll, where ResourceManager looks for it, not into the main assembly.
    resource_files = []
    resource_names = []
    culture_resources = {}
    if hasattr(ctx.attr, "resources"):
        if type(ctx.attr.resources) == "dict":
            for res_target, logical_name in ctx.attr.resources.items():
                for f in res_target.files.to_list():
                    resource_files.append(f)

                    # A .resx compiles to .resources, which ResourceManager("<assembly>.<name>") looks up.
                    default_name = f.basename[:-len(".resx")] + ".resources" if f.extension == "resx" else f.basename
                    log_name = logical_name if logical_name else (assembly + "." + default_name)
                    resource_names.append(log_name)
                    culture = _resx_culture(f)
                    if culture:
                        culture_resources.setdefault(culture, []).append(("-resource:%s," + log_name.replace("%", "%%"), f))
                    else:
                        args.append(("-resource:%s," + log_name.replace("%", "%%"), f))
        else:
            for f in ctx.files.resources:
                resource_files.append(f)
                resource_names.append(f.basename)
                args.append(("-resource:%s", f))

    # Sources
    parts_info = None
    if application_parts_tool and all_compile_refs:
        # The SDK reads the implementation assemblies of projects, which keep references used only in method bodies.
        parts_info = ctx.actions.declare_file(ctx.label.name + ".MvcApplicationPartsAssemblyInfo.cs")
        parts_args = ctx.actions.args()
        parts_args.set_param_file_format("multiline")
        parts_args.use_param_file("--application-parts=%s", use_always = True)
        parts_args.add_all(QUIRKS.mvc_application_parts.assemblies, format_each = "mvc=%s")
        parts_args.add_all(dep_assemblies, map_each = _application_parts_mapping)
        parts_args.add_all(pack_refs + all_compile_refs, format_each = "assembly=%s")
        parts_env = dict(toolchain.dotnet_env) if toolchain.dotnet_env else dict(SEALED_DOTNET_ENV)
        parts_env["DOTNET_ROOT"] = toolchain.dotnet_muxer.dirname
        parts_env["PATH"] = "C:\\Windows\\System32;C:\\Windows" if "win" in toolchain.host_rid else "/usr/bin:/bin"
        ctx.actions.run(
            toolchain = Label("//csharp:toolchain_type"),
            executable = toolchain.dotnet_muxer,
            inputs = depset(
                [application_parts_tool.dll, application_parts_tool.runtimeconfig] + pack_refs + all_compile_refs,
                transitive = [toolchain.runtime_pack] + ([toolchain.dotnet_runtime_files] if toolchain.dotnet_runtime_files else []) + [
                    dep[CSharpInfo].transitive_runtime_dlls
                    for dep in direct_deps_and_exports
                    if CSharpInfo in dep
                ],
            ),
            arguments = [
                "exec",
                "--runtimeconfig",
                application_parts_tool.runtimeconfig.path,
                application_parts_tool.dll.path,
                parts_args,
                "--output=" + parts_info.path,
            ],
            outputs = [parts_info],
            env = parts_env,
            mnemonic = "CSharpApplicationParts",
            progress_message = "Finding MVC application parts %{label}",
            use_default_shell_env = False,
        )
    shared_srcs = list(srcs) + synthesized_srcs + list(extra_srcs) + ([parts_info] if parts_info else [])

    # A directory in srcs, such as a generator's tree artifact, adds the .cs files it holds when the action runs.
    src_dirs = [s for s in shared_srcs if s.is_directory]
    for s in shared_srcs:
        if not s.is_directory:
            args.append(("%s", s))

    # Inputs strictly limited to srcs, resources, toolchain ref_pack, analyzers, and transitive_compile_refs
    direct_inputs = [toolchain.csc_dll] + shared_srcs + resource_files + editorconfig_files + additional_files + internal_refs.values() + global_configs
    transitive_inputs = [toolchain.ref_pack, net_analyzers, depset(web_analyzers + razor_generator + trim_analyzers, transitive = [code_style_analyzers]), analyzers_depset] + ([depset(dep_compile_refs)] if dropped else transitive_compile_depsets) + aspnet_depsets

    # Bazel keys a persistent worker on its tools, so a changed CscWorker.dll starts a new worker.
    worker_tools = toolchain.csc_worker_files
    compiler_executable = toolchain.dotnet_muxer
    worker_args = ctx.actions.args()
    worker_args.add("exec")
    worker_args.add(toolchain.csc_worker)
    worker_args.add_all([toolchain.csc_dll], format_each = "--roslyn-dir=%s", map_each = _dirname)
    worker_args.add("--persistent_worker")
    compiler_prefix = [worker_args]
    execution_requirements = {
        "requires-worker-protocol": "proto",
        # CscWorker handles one request at a time, so Bazel runs one worker per concurrent compile.
        "supports-workers": "1",
    }
    if toolchain.supports_path_mapping:
        # Every path reaches csc through an Args File, so Bazel can map them all.
        execution_requirements["supports-path-mapping"] = "1"

    compile_args = ctx.actions.args()
    compile_args.use_param_file("@%s", use_always = True)
    compile_args.set_param_file_format("multiline")
    compile_args.add(out_dll, format = "-out:%s")
    compile_args.add(refout_dll, format = "-refout:%s")
    compile_args.add(pdb, format = "-pdb:%s")
    if xml_doc:
        compile_args.add(xml_doc, format = "-doc:%s")
    _add_flags(compile_args, args)
    compile_args.add_all(src_dirs)
    compile_args.add(assembly_info_file)
    if parts_info:
        compile_args.add(parts_info, format = "--optional-source=%s")
    compile_env = dict(toolchain.dotnet_env) if toolchain.dotnet_env else dict(SEALED_DOTNET_ENV)
    compile_env["DOTNET_ROOT"] = toolchain.dotnet_muxer.dirname
    is_win = "win" in toolchain.host_rid
    compile_env["PATH"] = "C:\\Windows\\System32;C:\\Windows" if is_win else "/usr/bin:/bin"

    ctx.actions.run(
        toolchain = Label("//csharp:toolchain_type"),
        outputs = [out_dll, refout_dll, pdb] + ([xml_doc] if xml_doc else []),
        inputs = depset(direct = direct_inputs + [assembly_info_file], transitive = transitive_inputs),
        tools = worker_tools,
        executable = compiler_executable,
        arguments = compiler_prefix + [compile_args],
        mnemonic = "CSharpCompile",
        progress_message = "Compiling C# %{label}",
        use_default_shell_env = False,
        execution_requirements = execution_requirements,
        env = compile_env,
    )

    # InternalsVisibleTo keeps internal members in the -refout assembly, so every dependent would recompile on an
    # internal edit. Non-friends get a public reference assembly built without it instead.
    # https://github.com/dotnet/roslyn/blob/main/docs/features/refout.md
    public_ref = refout_dll
    own_friend_refs = []
    if internals_visible_to:
        # csc names the assembly after the -out file, so the public reference assembly keeps the plain name in its
        # own directory.
        public_ref = ctx.actions.declare_file(out_dir + ctx.label.name + "_public_ref/" + assembly + ".dll")
        public_info_file = ctx.actions.declare_file(ctx.label.name + ".PublicAssemblyInfo.g.cs")
        ctx.actions.write(
            output = public_info_file,
            content = "\n".join(public_info_lines) + "\n",
        )
        public_args = ctx.actions.args()
        public_args.use_param_file("@%s", use_always = True)
        public_args.set_param_file_format("multiline")
        public_args.add(public_ref, format = "-out:%s")
        public_args.add("-refonly")
        _add_flags(public_args, args)
        public_args.add_all(src_dirs)

        # The compile action already reports every warning and runs the analyzers. Generators still run.
        public_args.add_all(["-warn:0", "-warnaserror-", "-skipanalyzers+"])
        public_args.add(public_info_file)
        ctx.actions.run(
            toolchain = Label("//csharp:toolchain_type"),
            outputs = [public_ref],
            inputs = depset(direct = direct_inputs + [public_info_file], transitive = transitive_inputs),
            tools = worker_tools,
            executable = compiler_executable,
            arguments = compiler_prefix + [public_args],
            mnemonic = "CSharpPublicRef",
            progress_message = "Compiling C# public reference assembly %{label}",
            use_default_shell_env = False,
            execution_requirements = execution_requirements,
            env = compile_env,
        )
        own_friend_refs.append(struct(
            public = public_ref,
            internal = refout_dll,
            # csc matches friend names ignoring case.
            friends = tuple([f.split(",")[0].strip().lower() for f in internals_visible_to]),
        ))

    satellites = []
    for culture, resources in sorted(culture_resources.items()):
        satellite = ctx.actions.declare_file(out_dir + culture + "/" + assembly + ".resources.dll")
        satellite_info = ctx.actions.declare_file(ctx.label.name + "." + culture + ".SatelliteInfo.g.cs")
        ctx.actions.write(
            output = satellite_info,
            content = "\n".join(public_info_lines + ["[assembly: global::System.Reflection.AssemblyCulture(\"%s\")]" % culture]) + "\n",
        )
        satellite_args = ctx.actions.args()
        satellite_args.use_param_file("@%s", use_always = True)
        satellite_args.set_param_file_format("multiline")
        satellite_args.add(satellite, format = "-out:%s")
        satellite_args.add_all(["-target:library", "-noconfig", "-nostdlib+", "-deterministic+", "-utf8output", "-nologo"])
        satellite_args.add_all(toolchain.ref_pack, format_each = "-reference:%s")
        _add_flags(satellite_args, resources)
        satellite_args.add(satellite_info)
        ctx.actions.run(
            toolchain = Label("//csharp:toolchain_type"),
            outputs = [satellite],
            inputs = depset(direct = [toolchain.csc_dll, satellite_info] + [f for _, f in resources], transitive = [toolchain.ref_pack]),
            tools = worker_tools,
            executable = compiler_executable,
            arguments = compiler_prefix + [satellite_args],
            mnemonic = "CSharpSatellite",
            progress_message = "Compiling C# %s satellite assembly %%{label}" % culture,
            use_default_shell_env = False,
            execution_requirements = execution_requirements,
            env = compile_env,
        )
        satellites.append(satellite)
    transitive_satellites = depset(satellites, transitive = [
        dep[CSharpInfo].transitive_satellites
        for dep in direct_deps_and_exports
        if CSharpInfo in dep
    ])

    transitive_compile_refs = depset(
        direct = [public_ref],
        transitive = transitive_compile_depsets,
        order = "preorder",
    )

    transitive_assemblies = depset(
        direct = [struct(
            target_framework = target_framework,
            runtime_dll = out_dll,
            pdb = pdb,
            compile_refs = tuple({f: None for f in [refout_dll, public_ref]}.keys()),
            application_part = bool([f for f in razor_srcs if f.extension == "cshtml"]),
        )],
        transitive = [dep_assemblies],
        order = "preorder",
    )

    transitive_runtime_dlls = depset(
        direct = [out_dll],
        transitive = [dep[CSharpInfo].transitive_runtime_dlls for dep in direct_deps_and_exports if CSharpInfo in dep],
        order = "preorder",
    )

    # A shared library's own dynamic deps, such as a cc_shared_library's dynamic_deps, ride in its runfiles.
    native_libs = [
        f
        for t in getattr(ctx.attr, "native_libs", [])
        for f in t[DefaultInfo].default_runfiles.files.to_list()
        if f.extension in ("so", "dylib", "dll")
    ]
    transitive_native_libs = depset(
        getattr(ctx.files, "native_libs", []) + native_libs,
        transitive = [dep[CSharpInfo].transitive_native_libs for dep in direct_deps_and_exports if CSharpInfo in dep],
        order = "preorder",
    )

    transitive_pdbs = depset(
        direct = [pdb],
        transitive = [dep[CSharpInfo].transitive_pdbs for dep in direct_deps_and_exports if CSharpInfo in dep],
        order = "preorder",
    )

    transitive_test_runtime_dlls = depset(
        transitive = [dep[CSharpInfo].transitive_test_runtime_dlls for dep in direct_deps_and_exports if CSharpInfo in dep],
    )

    csharp_info = CSharpInfo(
        target_framework = target_framework,
        # The IDE project compiles the same assembly info, references and resources, friends' internals included.
        compilation = struct(**dict(
            compilation_fields,
            analyzers = [a for a in analyzers if a not in pack_analyzer_names],
            generated_sources = compilation.generated_sources + [assembly_info_file],
            razor_target_paths = razor_target_paths,
            references = all_compile_refs,
            reference_aliases = reference_aliases,
            resources = [struct(file = f, logical_name = n) for f, n in zip(resource_files, resource_names)],
            additional_files = user_additional_files,
            editorconfig_files = editorconfig_files,
        )),
        compile_ref = refout_dll,
        compile_refs = (public_ref,),
        runtime_dll = out_dll,
        pdb = pdb,
        xml_doc = xml_doc,
        transitive_assemblies = transitive_assemblies,
        transitive_compile_refs = transitive_compile_refs,
        transitive_runtime_dlls = transitive_runtime_dlls,
        transitive_native_libs = transitive_native_libs,
        transitive_pdbs = transitive_pdbs,
        transitive_test_runtime_dlls = transitive_test_runtime_dlls,
        framework_references = frameworks,
        nuget_packages = _nuget_packages([dep[CSharpInfo] for dep in direct_deps_and_exports if CSharpInfo in dep]),
        friend_refs = depset(own_friend_refs, transitive = [friend_refs]),
        transitive_satellites = transitive_satellites,
        transitive_content = _transitive_content(ctx, direct_deps_and_exports, out_dll),
    )

    default_info = DefaultInfo(
        files = depset([out_dll, refout_dll, pdb] + ([public_ref] if internals_visible_to else []) + ([xml_doc] if xml_doc else [])),
        runfiles = ctx.runfiles(
            files = [out_dll, pdb] + ([xml_doc] if xml_doc else []) + resource_files + getattr(ctx.files, "content", []),
            transitive_files = depset(transitive_runtime_dlls.to_list(), transitive = [transitive_satellites]),
        ).merge(library_runfiles(ctx, direct_deps_and_exports)),
    )

    providers = [csharp_info, default_info]

    if not is_analyzer:
        providers.append(coverage_common.instrumented_files_info(
            ctx,
            source_attributes = ["srcs"],
            dependency_attributes = ["deps", "exports"],
            extensions = ["cs"],
            metadata_files = [pdb],
        ))

    if is_analyzer:
        analyzer_info = CSharpAnalyzerInfo(
            analyzers = depset([out_dll]),
            nuget_packages = depset(),
        )
        providers.append(analyzer_info)

    return providers

def _csharp_import_impl(ctx):
    compile_refs = list(ctx.files.compile_refs) if hasattr(ctx.files, "compile_refs") else []
    runtime_dlls = list(ctx.files.runtime_dlls) if hasattr(ctx.files, "runtime_dlls") else []
    dlls = list(ctx.files.dlls) if hasattr(ctx.files, "dlls") else []
    native_libs = list(ctx.files.native_libs) if hasattr(ctx.files, "native_libs") else []
    analyzers = list(ctx.files.analyzers) if hasattr(ctx.files, "analyzers") else []
    test_runtime_dlls = list(ctx.files.test_runtime_dlls) if hasattr(ctx.files, "test_runtime_dlls") else []
    satellites = list(getattr(ctx.files, "satellites", []))

    if not compile_refs and dlls:
        compile_refs = dlls
    if not runtime_dlls and dlls:
        runtime_dlls = dlls
    if not compile_refs and runtime_dlls:
        compile_refs = runtime_dlls
    if not runtime_dlls and compile_refs:
        runtime_dlls = compile_refs

    direct_deps = list(ctx.attr.deps) + list(getattr(ctx.attr, "exports", []))

    transitive_compile_depsets = []
    if compile_refs:
        transitive_compile_depsets.append(depset(compile_refs, order = "preorder"))

    transitive_runtime_depsets = []
    if runtime_dlls:
        transitive_runtime_depsets.append(depset(runtime_dlls, order = "preorder"))

    transitive_native_depsets = []
    if native_libs:
        transitive_native_depsets.append(depset(native_libs, order = "preorder"))

    transitive_test_runtime_depsets = [depset(test_runtime_dlls)]
    transitive_satellite_depsets = [depset(satellites)]
    transitive_pdb_depsets = []

    analyzer_depsets = []
    if analyzers:
        analyzer_depsets.append(depset(analyzers))

    plugins = list(getattr(ctx.attr, "plugins", []))
    nuget_package = getattr(ctx.attr, "nuget_package", "")
    for plugin in plugins:
        if CSharpAnalyzerInfo in plugin:
            analyzer_depsets.append(plugin[CSharpAnalyzerInfo].analyzers)

    for dep in direct_deps:
        if CSharpInfo in dep:
            transitive_compile_depsets.append(dep[CSharpInfo].transitive_compile_refs)
            transitive_runtime_depsets.append(dep[CSharpInfo].transitive_runtime_dlls)
            transitive_native_depsets.append(dep[CSharpInfo].transitive_native_libs)
            transitive_test_runtime_depsets.append(dep[CSharpInfo].transitive_test_runtime_dlls)
            transitive_satellite_depsets.append(dep[CSharpInfo].transitive_satellites)
            transitive_pdb_depsets.append(dep[CSharpInfo].transitive_pdbs)
        if CSharpAnalyzerInfo in dep:
            analyzer_depsets.append(dep[CSharpAnalyzerInfo].analyzers)

    transitive_compile_refs = depset(transitive = transitive_compile_depsets, order = "preorder")
    transitive_runtime_dlls = depset(transitive = transitive_runtime_depsets, order = "preorder")
    transitive_native_libs = depset(transitive = transitive_native_depsets, order = "preorder")
    analyzers_depset = depset(transitive = analyzer_depsets)
    analyzer_packages = _nuget_packages(
        [p[CSharpAnalyzerInfo] for p in plugins + direct_deps if CSharpAnalyzerInfo in p],
        analyzers,
        nuget_package,
    )

    primary_compile_ref = compile_refs[0] if compile_refs else None
    primary_runtime_dll = runtime_dlls[0] if runtime_dlls else None

    csharp_info = CSharpInfo(
        target_framework = getattr(ctx.attr, "target_framework", ""),
        compile_ref = primary_compile_ref,
        compile_refs = tuple(compile_refs),
        runtime_dll = primary_runtime_dll,
        pdb = None,
        xml_doc = None,
        transitive_assemblies = depset(order = "preorder", transitive = [
            dep[CSharpInfo].transitive_assemblies
            for dep in direct_deps
            if CSharpInfo in dep
        ]),
        transitive_compile_refs = transitive_compile_refs,
        transitive_runtime_dlls = transitive_runtime_dlls,
        transitive_native_libs = transitive_native_libs,
        transitive_pdbs = depset(transitive = transitive_pdb_depsets, order = "preorder"),
        transitive_test_runtime_dlls = depset(transitive = transitive_test_runtime_depsets),
        transitive_satellites = depset(transitive = transitive_satellite_depsets),
        transitive_content = _transitive_content(ctx, direct_deps),
        framework_references = framework_references(ctx, direct_deps),
        nuget_packages = _nuget_packages(
            [dep[CSharpInfo] for dep in direct_deps if CSharpInfo in dep],
            compile_refs,
            nuget_package,
        ),
        interceptors_namespaces = depset(getattr(ctx.attr, "interceptors_namespaces", []), transitive = [
            dep[CSharpInfo].interceptors_namespaces
            for dep in direct_deps
            if CSharpInfo in dep
        ]),
        friend_refs = depset(transitive = [
            dep[CSharpInfo].friend_refs
            for dep in direct_deps
            if CSharpInfo in dep
        ]),
    )

    all_files = list(compile_refs) + list(runtime_dlls) + list(native_libs) + list(analyzers)
    default_info = DefaultInfo(
        files = depset(all_files),
        runfiles = ctx.runfiles(
            files = runtime_dlls + native_libs,
            transitive_files = depset(transitive = [transitive_runtime_dlls, transitive_native_libs] + transitive_satellite_depsets),
        ).merge(library_runfiles(ctx, direct_deps)),
    )

    providers = [csharp_info, default_info]

    # Package analyzers flow to every project that references the package, directly or not, like NuGet restore.
    if analyzer_depsets:
        providers.append(CSharpAnalyzerInfo(analyzers = analyzers_depset, nuget_packages = analyzer_packages))

    return providers

def _csharp_library_impl(ctx):
    if not ctx.files.srcs and (getattr(ctx.files, "compile_refs", []) or getattr(ctx.files, "runtime_dlls", []) or getattr(ctx.files, "dlls", [])):
        return _csharp_import_impl(ctx)
    return compile(ctx, ctx.files.srcs, ctx.attr.deps, ctx.attr.exports, ctx.attr.target_framework)

def _csharp_analyzer_library_impl(ctx):
    if not ctx.files.srcs:
        dlls = getattr(ctx.files, "dlls", []) or getattr(ctx.files, "analyzers", [])
        return [
            CSharpAnalyzerInfo(
                analyzers = depset(dlls),
                nuget_packages = _nuget_packages([], dlls, ctx.attr.nuget_package),
            ),
            DefaultInfo(files = depset(dlls)),
        ]
    return compile(ctx, ctx.files.srcs, ctx.attr.deps, ctx.attr.exports, ctx.attr.target_framework, is_analyzer = True)

def _csharp_analyzer_import_impl(ctx):
    dlls = list(ctx.files.dlls) + list(ctx.files.analyzers)
    return [
        CSharpAnalyzerInfo(
            analyzers = depset(dlls + ctx.files.analysis_level_configs + ctx.files.editorconfig_files),
            nuget_packages = _nuget_packages([], dlls, ctx.attr.nuget_package),
        ),
        DefaultInfo(files = depset(dlls)),
    ]

NATIVE_LIBS_DOC = "Shared libraries for `DllImport`, such as a `cc_shared_library`. They land next to the app's dll, with the shared libraries in their runfiles, for every app that depends on this target. A plain `cc_library` needs a `cc_shared_library` around it."

_COMMON_ATTRS = {
    "_target_framework_flag": TARGET_FRAMEWORK_FLAG_ATTR,
    "additional_compiler_options": attr.string_list(
        default = [],
        doc = ADDITIONAL_COMPILER_OPTIONS_DOC,
    ),
    "additional_files": attr.label_list(
        allow_files = True,
        default = [],
        doc = ADDITIONAL_FILES_DOC,
    ),
    "reference_aliases": attr.label_keyed_string_dict(
        default = {},
        doc = REFERENCE_ALIASES_DOC,
    ),
    "allow_unsafe_blocks": attr.bool(
        default = False,
        doc = ALLOW_UNSAFE_BLOCKS_DOC,
    ),
    "analyzers": attr.label_list(
        allow_files = [".dll"],
        default = [],
        doc = "Precompiled Roslyn analyzer DLL files.",
    ),
    "compile_refs": attr.label_list(
        allow_files = [".dll"],
        default = [],
        doc = "Precompiled reference assembly DLL files.",
    ),
    "data": attr.label_list(
        allow_files = True,
        default = [],
        doc = DATA_DOC,
    ),
    "defines": attr.string_list(
        default = [],
        doc = DEFINES_DOC,
    ),
    "deps": attr.label_list(
        default = [],
        doc = "Direct dependency libraries.",
        providers = [[CSharpInfo]],
    ),
    "dlls": attr.label_list(
        allow_files = [".dll"],
        default = [],
        doc = "Precompiled implementation assembly DLL files.",
    ),
    "editorconfig_files": attr.label_list(
        allow_files = True,
        default = [],
        doc = EDITORCONFIG_FILES_DOC,
    ),
    "exports": attr.label_list(
        default = [],
        doc = "Dependencies exported to downstream consumers.",
        providers = [[CSharpInfo]],
    ),
    "native_libs": attr.label_list(
        allow_files = True,
        default = [],
        doc = NATIVE_LIBS_DOC,
    ),
    "nowarn": attr.string_list(
        default = [],
        doc = "Compiler diagnostic codes to suppress, the same as MSBuild `NoWarn`. CS1701 and CS1702 are always " +
              "suppressed like in MSBuild, so a target on a newer framework than its dependencies builds quietly.",
    ),
    "content": attr.label_list(
        allow_files = True,
        default = [],
        doc = "Static files placed in the app directory of every `csharp_binary` and `csharp_test` that " +
              "depends on this library, at their path relative to their package, so `cfg/app.json` lands at " +
              "`cfg/app.json`. Same as MSBuild `Content` items with `CopyToOutputDirectory` in a referenced " +
              "project. Use `copy_to_output` to pick another path.",
    ),
    "copy_to_output": attr.label_keyed_string_dict(
        allow_files = True,
        default = {},
        doc = COPY_TO_OUTPUT_DOC,
    ),
    "framework_references": attr.string_list(
        default = [],
        doc = FRAMEWORK_REFERENCES_DOC,
    ),
    "enable_configuration_binding_generator": attr.bool(
        default = False,
        doc = ENABLE_CONFIGURATION_BINDING_GENERATOR_DOC,
    ),
    "enable_request_delegate_generator": attr.bool(
        default = False,
        doc = ENABLE_REQUEST_DELEGATE_GENERATOR_DOC,
    ),
    "enforce_code_style_in_build": attr.bool(
        default = False,
        doc = ENFORCE_CODE_STYLE_IN_BUILD_DOC,
    ),
    "enable_aot_analyzer": attr.bool(
        default = False,
        doc = ENABLE_AOT_ANALYZER_DOC,
    ),
    "enable_single_file_analyzer": attr.bool(
        default = False,
        doc = ENABLE_SINGLE_FILE_ANALYZER_DOC,
    ),
    "enable_trim_analyzer": attr.bool(
        default = False,
        doc = ENABLE_TRIM_ANALYZER_DOC,
    ),
    "publish_trimmed": attr.bool(
        default = False,
        doc = PUBLISH_TRIMMED_DOC,
    ),
    "generate_assembly_info": attr.bool(
        default = True,
        doc = GENERATE_ASSEMBLY_INFO_DOC,
    ),
    "generate_documentation_file": attr.bool(
        default = False,
        doc = GENERATE_DOCUMENTATION_FILE_DOC,
    ),
    "implicit_usings": attr.bool(
        default = True,
        doc = "Synthesize implicit global usings namespace imports.",
    ),
    "internals_visible_to": attr.string_list(
        default = [],
        doc = INTERNALS_VISIBLE_TO_DOC,
    ),
    "nullable": attr.string(
        default = "enable",
        doc = NULLABLE_DOC,
        values = ["enable", "disable", "warnings", "annotations"],
    ),
    "langversion": attr.string(
        doc = LANGVERSION_DOC,
    ),
    "output_assembly": attr.string(
        default = "",
        doc = OUTPUT_ASSEMBLY_DOC,
    ),
    "plugins": attr.label_list(
        default = [],
        doc = "Roslyn analyzer and generator plugins.",
        providers = [[CSharpAnalyzerInfo]],
    ),
    "resources": attr.label_keyed_string_dict(
        allow_files = True,
        default = {},
        doc = RESOURCES_DOC,
    ),
    "runtime_dlls": attr.label_list(
        allow_files = [".dll"],
        default = [],
        doc = "Precompiled runtime implementation assembly DLL files.",
    ),
    "usings": attr.string_list(
        default = [],
        doc = USINGS_DOC,
    ),
    "version": attr.string(
        default = "1.0.0",
        doc = VERSION_DOC,
    ),
    "warn_as_error": attr.bool(
        default = False,
        doc = "Treat compiler warnings as errors, the same as MSBuild `TreatWarningsAsErrors`. Warnings that " +
              "`nowarn` suppresses, and CS1701 and CS1702, never fail the build.",
    ),
    "warning_level": attr.int(
        default = -1,
        doc = WARNING_LEVEL_DOC,
    ),
    "sdk": attr.string(
        default = QUIRKS.default_sdk,
        doc = SDK_DOC,
        values = sorted(QUIRKS.sdks),
    ),
    "srcs": attr.label_list(
        allow_files = [".cs", ".razor", ".cshtml"],
        default = [],
        doc = SRCS_DOC,
    ),
    "target_framework": attr.string(
        default = "",
        doc = TARGET_FRAMEWORK_DOC,
        values = [""] + TARGET_FRAMEWORKS,
    ),
    "target_type": attr.string(
        default = "library",
        doc = "Compiler target type output flag.",
    ),
}

_IMPORT_ATTRS = {
    "nuget_package": attr.string(
        doc = NUGET_PACKAGE_DOC,
    ),
    "analyzers": attr.label_list(
        allow_files = [".dll"],
        default = [],
        doc = "Precompiled Roslyn analyzer DLL files.",
    ),
    "compile_refs": attr.label_list(
        allow_files = [".dll"],
        default = [],
        doc = "Precompiled reference assembly DLL files.",
    ),
    "deps": attr.label_list(
        default = [],
        doc = "Direct dependency libraries.",
        providers = [[CSharpInfo]],
    ),
    "dlls": attr.label_list(
        allow_files = [".dll"],
        default = [],
        doc = "Precompiled implementation assembly DLL files.",
    ),
    "exports": attr.label_list(
        default = [],
        doc = "Dependencies exported to downstream consumers.",
        providers = [[CSharpInfo]],
    ),
    "framework_references": attr.string_list(
        default = [],
        doc = FRAMEWORK_REFERENCES_DOC,
    ),
    "interceptors_namespaces": attr.string_list(
        default = [],
        doc = "Namespaces to enable interceptors in for targets that compile against this import, merged into one `-features:InterceptorsNamespaces=` with those of other imports and `additional_compiler_options`. NuGet package repos set it from the InterceptorsNamespaces their MSBuild targets always add.",
    ),
    "native_libs": attr.label_list(
        allow_files = True,
        default = [],
        doc = "Unmanaged target platform shared libraries.",
    ),
    "plugins": attr.label_list(
        default = [],
        doc = "Roslyn analyzer and generator plugins.",
        providers = [[CSharpAnalyzerInfo]],
    ),
    "runtime_dlls": attr.label_list(
        allow_files = [".dll"],
        default = [],
        doc = "Precompiled runtime implementation assembly DLL files.",
    ),
    "satellites": attr.label_list(
        allow_files = [".dll"],
        default = [],
        doc = "Satellite resource assemblies, each in a directory named after its culture such as `fr/Name.resources.dll`. An executable places them in that directory next to its assembly.",
    ),
    "test_runtime_dlls": attr.label_list(
        allow_files = [".dll"],
        default = [],
        doc = "DLL files that restore copies next to a test, such as VSTest adapters. A `csharp_test` with `target_type = \"library\"` stages them next to the test assembly.",
    ),
    "target_framework": attr.string(
        default = "",
        doc = "Target framework moniker string.",
    ),
}

csharp_library = rule(
    doc = "Compiles C# source files into reference and implementation assemblies.",
    implementation = _csharp_library_impl,
    attrs = _COMMON_ATTRS,
    cfg = target_framework_transition,
    toolchains = [CSHARP_TOOLCHAIN],
)

csharp_analyzer_library = rule(
    doc = "Compiles Roslyn analyzer or source generator assemblies.",
    implementation = _csharp_analyzer_library_impl,
    attrs = dict(
        _COMMON_ATTRS,
        content = attr.label_list(allow_files = True, default = [], doc = "Like a library's `content`, when this target is in `deps`. Unused through `plugins`."),
        copy_to_output = attr.label_keyed_string_dict(allow_files = True, default = {}, doc = "Like a library's `copy_to_output`, when this target is in `deps`. Unused through `plugins`."),
    ) | {
        "nuget_package": attr.string(
            doc = NUGET_PACKAGE_DOC,
        ),
    },
    cfg = target_framework_transition,
    toolchains = [CSHARP_TOOLCHAIN],
)

csharp_import = rule(
    doc = "Imports precompiled reference and implementation assemblies.",
    implementation = _csharp_import_impl,
    attrs = _IMPORT_ATTRS,
)

csharp_analyzer_import = rule(
    doc = "Imports precompiled Roslyn analyzer and source generator assemblies.",
    implementation = _csharp_analyzer_import_impl,
    attrs = {
        "analysis_level_configs": attr.label_list(
            allow_files = [".globalconfig"],
            default = [],
            doc = "The `analysislevel_<N>_default.globalconfig` files of the Microsoft.CodeAnalysis.NetAnalyzers package. A compile passes the one for its target framework, like the package's targets in dotnet build.",
        ),
        "analyzers": attr.label_list(
            allow_files = [".dll"],
            default = [],
            doc = "Precompiled Roslyn analyzer DLL files.",
        ),
        "dlls": attr.label_list(
            allow_files = [".dll"],
            default = [],
            doc = "Precompiled implementation assembly DLL files.",
        ),
        "editorconfig_files": attr.label_list(
            allow_files = [".globalconfig"],
            default = [],
            doc = "Global analyzer configs that every target using these analyzers passes with `-analyzerconfig`, like the `EditorConfigFiles` items a package's targets add in dotnet build.",
        ),
        "nuget_package": attr.string(
            doc = NUGET_PACKAGE_DOC,
        ),
    },
)

COMMON_ATTRS = _COMMON_ATTRS
