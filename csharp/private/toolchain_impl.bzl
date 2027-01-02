"""Toolchain implementation for rules_csharp."""

load(":providers.bzl", "CSharpToolchainInfo")

SEALED_DOTNET_ENV = {
    "APPDATA": ".dotnet_scratch",
    "DOTNET_CLI_HOME": ".dotnet_scratch",
    "DOTNET_CLI_TELEMETRY_OPTOUT": "1",
    "DOTNET_MULTILEVEL_LOOKUP": "0",
    "DOTNET_NOLOGO": "1",
    "DOTNET_SKIP_FIRST_TIME_EXPERIENCE": "1",
    "DOTNET_SYSTEM_GLOBALIZATION_INVARIANT": "1",
    "HOME": ".dotnet_scratch",
    "MSBUILDDISABLENODEREUSE": "1",
    "USERPROFILE": ".dotnet_scratch",
    "VBCSCOMPILER_TTL": "0",
}

_PackageOverridesInfo = provider(
    doc = "The packages a targeting pack replaces, by lowercased id, with the newest version it replaces.",
    fields = ["overrides"],
)

package_overrides = rule(
    doc = "The data/PackageOverrides.txt of a targeting pack.",
    implementation = lambda ctx: [_PackageOverridesInfo(overrides = ctx.attr.overrides)],
    attrs = {"overrides": attr.string_dict()},
)

def _csharp_toolchain_impl(ctx):
    ref_files = []
    if ctx.attr.ref_pack:
        ref_files = ctx.files.ref_pack

    aspnet_files = []
    if ctx.attr.aspnetcore_ref_pack:
        aspnet_files = ctx.files.aspnetcore_ref_pack

    worker_files = ctx.files.csc_worker_files + ctx.files.csc_worker + ctx.attr.csc_worker[DefaultInfo].default_runfiles.files.to_list()

    runtime_files = []
    if ctx.attr.runtime_pack:
        runtime_files = ctx.files.runtime_pack

    toolchain_info = CSharpToolchainInfo(
        aspnetcore_ref_pack = depset(aspnet_files),
        aspnetcore_ref_pack_analyzers = depset(ctx.files.aspnetcore_ref_pack_analyzers),
        code_style_analyzers = depset(ctx.files.code_style_analyzers),
        csc_dll = ctx.file.csc_dll,
        csc_worker = ctx.file.csc_worker,
        csc_worker_files = depset(worker_files),
        dotnet_env = dict(SEALED_DOTNET_ENV),
        dotnet_muxer = ctx.file.dotnet_muxer,
        dotnet_runtime_files = depset(ctx.files.dotnet_runtime_files),
        host_model = ctx.file.host_model,
        host_pack = ctx.file.host_pack,
        host_rid = ctx.attr.host_rid,
        net_analyzers = depset([f for f in ctx.files.net_analyzers if f.extension == "dll"]),
        analysis_level_configs = {f.basename: f for f in ctx.files.net_analyzers if f.extension == "globalconfig"},
        package_overrides = struct(
            netcore = ctx.attr.package_overrides[_PackageOverridesInfo].overrides if ctx.attr.package_overrides else {},
            aspnetcore = ctx.attr.aspnetcore_package_overrides[_PackageOverridesInfo].overrides if ctx.attr.aspnetcore_package_overrides else {},
        ),
        razor_generator = depset(ctx.files.razor_generator),
        web_analyzers = depset(ctx.files.web_analyzers),
        ref_pack = depset(ref_files),
        ref_pack_analyzers = depset(ctx.files.ref_pack_analyzers),
        runtime_muxer = ctx.file.runtime_muxer or ctx.file.dotnet_muxer,
        runtime_pack = depset(runtime_files),
        sdk_files = depset(ctx.files.sdk_files),
        sdk_version = ctx.attr.sdk_version,
        supports_path_mapping = ctx.attr.supports_path_mapping,
        target_framework = ctx.attr.target_framework,
        target_rid = ctx.attr.target_rid,
        trim_analyzers = depset(ctx.files.trim_analyzers),
    )

    return [
        platform_common.ToolchainInfo(
            csharp_info = toolchain_info,
            csharp = toolchain_info,
            toolchain_info = toolchain_info,
        ),
        toolchain_info,
    ]

csharp_toolchain = rule(
    doc = "Defines a C# toolchain linking host SDK tools to target framework packs.",
    implementation = _csharp_toolchain_impl,
    attrs = {
        "aspnetcore_ref_pack": attr.label_list(
            allow_files = True,
            cfg = "target",
            doc = "Reference assembly files for Microsoft.AspNetCore.App.",
        ),
        "aspnetcore_ref_pack_analyzers": attr.label_list(
            allow_files = True,
            cfg = "target",
            doc = "Source generator and analyzer files the Microsoft.AspNetCore.App targeting pack ships.",
        ),
        "csc_dll": attr.label(
            allow_single_file = True,
            cfg = "exec",
            doc = "Host file for Roslyn csc.dll compiler assembly.",
            mandatory = True,
        ),
        "csc_worker": attr.label(
            allow_single_file = [".dll"],
            cfg = "exec",
            doc = "CscWorker.dll, which dotnet runs as the persistent compile worker.",
            mandatory = True,
        ),
        "csc_worker_files": attr.label_list(
            allow_files = True,
            cfg = "exec",
            doc = "The dotnet runtime and compiler files that compiles run with, CscWorker included.",
        ),
        "dotnet_muxer": attr.label(
            allow_single_file = True,
            cfg = "exec",
            doc = "Host executable file for dotnet driver binary.",
            mandatory = True,
        ),
        "dotnet_runtime_files": attr.label_list(
            allow_files = True,
            cfg = "exec",
            doc = "The dotnet_muxer with the host/fxr and shared/Microsoft.NETCore.App files it needs to run an app.",
        ),
        "host_model": attr.label(
            allow_single_file = True,
            cfg = "exec",
            doc = "The SDK's Microsoft.NET.HostModel.dll, which writes and signs a macOS apphost. Without it, a binary built for macOS only gets a signature when built on macOS.",
        ),
        "host_pack": attr.label(
            allow_single_file = True,
            cfg = "target",
            doc = "Native application host binary template file for target platform.",
        ),
        "host_rid": attr.string(
            doc = "Host runtime identifier string.",
            mandatory = True,
        ),
        "aspnetcore_package_overrides": attr.label(
            cfg = "target",
            providers = [_PackageOverridesInfo],
            doc = "The package_overrides target of the Microsoft.AspNetCore.App targeting pack in aspnetcore_ref_pack.",
        ),
        "package_overrides": attr.label(
            cfg = "target",
            providers = [_PackageOverridesInfo],
            doc = "The package_overrides target of the Microsoft.NETCore.App targeting pack in ref_pack.",
        ),
        "ref_pack": attr.label_list(
            allow_files = True,
            cfg = "target",
            doc = "Reference assembly files for target framework.",
        ),
        "ref_pack_analyzers": attr.label_list(
            allow_files = True,
            cfg = "target",
            doc = "Source generator and analyzer files the targeting pack ships for every project of its framework.",
        ),
        "runtime_muxer": attr.label(
            allow_single_file = True,
            cfg = "target",
            doc = "The dotnet of the target platform, which the app's runtime directory carries. Defaults to dotnet_muxer.",
        ),
        "runtime_pack": attr.label_list(
            allow_files = True,
            cfg = "target",
            doc = "Runtime assembly files for target framework.",
        ),
        "sdk_files": attr.label_list(
            allow_files = True,
            cfg = "exec",
            doc = "Every file of the host .NET SDK, for running the dotnet CLI itself.",
        ),
        "supports_path_mapping": attr.bool(
            doc = "Whether compiles let Bazel map their paths under `--experimental_output_paths=strip`. Bazel 7 starts an unsandboxed worker outside the mapped paths, so set this only from Bazel 8 on.",
        ),
        "target_framework": attr.string(
            doc = "Target framework moniker string.",
            mandatory = True,
        ),
        "target_rid": attr.string(
            doc = "Target runtime identifier string.",
            mandatory = True,
        ),
        "code_style_analyzers": attr.label_list(
            allow_files = True,
            cfg = "exec",
            doc = "The SDK's C# code style analyzer dlls, which compiles pass when enforce_code_style_in_build is on.",
        ),
        "net_analyzers": attr.label_list(
            allow_files = True,
            cfg = "exec",
            doc = "The SDK's CA analyzer dlls and their analysislevel_<N>_default.globalconfig files.",
        ),
        "razor_generator": attr.label_list(
            allow_files = True,
            cfg = "exec",
            doc = "The SDK's Razor source generator dlls, which compiles pass as analyzers when srcs include .razor or .cshtml files.",
        ),
        "sdk_version": attr.string(
            doc = "Version of the SDK that razor_generator comes from, such as 11.0.101.",
        ),
        "trim_analyzers": attr.label_list(
            allow_files = True,
            cfg = "target",
            doc = "The ILLink analyzer dlls of the Microsoft.NET.ILLink.Tasks pack, which compiles pass once trim, AOT or single-file analysis is on.",
        ),
        "web_analyzers": attr.label_list(
            allow_files = True,
            cfg = "exec",
            doc = "The ASP.NET Core analyzer dlls the Web SDK passes to every C# project.",
        ),
    },
)
