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
        ref_pack = depset(ref_files),
        ref_pack_analyzers = depset(ctx.files.ref_pack_analyzers),
        runtime_muxer = ctx.file.runtime_muxer or ctx.file.dotnet_muxer,
        runtime_pack = depset(runtime_files),
        sdk_files = depset(ctx.files.sdk_files),
        supports_path_mapping = ctx.attr.supports_path_mapping,
        target_framework = ctx.attr.target_framework,
        target_rid = ctx.attr.target_rid,
        vstest_dll = ctx.file.vstest_dll if hasattr(ctx.file, "vstest_dll") else None,
        vstest_files = depset(ctx.files.vstest_files),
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
        "net_analyzers": attr.label_list(
            allow_files = True,
            cfg = "exec",
            doc = "The SDK's CA analyzer dlls and their analysislevel_<N>_default.globalconfig files.",
        ),
        "vstest_dll": attr.label(
            allow_single_file = True,
            cfg = "exec",
            doc = "Host file for vstest.console.dll test runner assembly.",
        ),
        "vstest_files": attr.label_list(
            allow_files = True,
            cfg = "exec",
            doc = "Files that vstest.console.dll loads from its own directory.",
        ),
    },
)
