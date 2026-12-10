"""Gives a generator the Roslyn assembly of the toolchain's compiler to compile against."""

def _roslyn_impl(ctx):
    toolchain = ctx.toolchains["//csharp:toolchain_type"].csharp_info
    roslyn = [f for f in toolchain.csc_worker_files.to_list() if f.basename == "Microsoft.CodeAnalysis.dll"]
    return [DefaultInfo(files = depset(roslyn))]

roslyn = rule(
    implementation = _roslyn_impl,
    toolchains = ["//csharp:toolchain_type"],
)
