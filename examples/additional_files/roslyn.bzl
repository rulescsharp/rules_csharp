"""Gives a generator the Roslyn assembly of the toolchain's compiler to compile against."""

def _roslyn_impl(ctx):
    toolchain = ctx.toolchains["@rules_csharp//csharp:toolchain_type"].csharp_info
    # The SDK's own Roslyn keeps the example self-contained. A real generator pins Microsoft.CodeAnalysis.CSharp from NuGet.
    roslyn = [f for f in toolchain.csc_worker_files.to_list() if f.basename == "Microsoft.CodeAnalysis.dll"]
    return [DefaultInfo(files = depset(roslyn))]

roslyn = rule(
    implementation = _roslyn_impl,
    toolchains = ["@rules_csharp//csharp:toolchain_type"],
)
