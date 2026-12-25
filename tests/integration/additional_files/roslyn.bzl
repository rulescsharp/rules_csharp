"""Gives a generator the Roslyn assembly of a .NET SDK to compile against."""

def _roslyn_impl(ctx):
    if ctx.files.sdk_files:
        roslyn = [f for f in ctx.files.sdk_files if f.path.endswith("/Roslyn/bincore/Microsoft.CodeAnalysis.dll")][:1]
    else:
        toolchain = ctx.toolchains["//csharp:toolchain_type"].csharp_info
        roslyn = [f for f in toolchain.csc_worker_files.to_list() if f.basename == "Microsoft.CodeAnalysis.dll"]
    return [DefaultInfo(files = depset(roslyn))]

roslyn = rule(
    implementation = _roslyn_impl,
    attrs = {"sdk_files": attr.label_list(allow_files = True)},
    toolchains = ["//csharp:toolchain_type"],
)
