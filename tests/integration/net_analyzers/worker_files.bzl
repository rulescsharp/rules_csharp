"""Gives a test the toolchain's CscWorker and the files a compile with the SDK's CA analyzers needs."""

def _rlocation(f):
    return f.short_path[3:] if f.short_path.startswith("../") else "_main/" + f.short_path

def _worker_files_impl(ctx):
    toolchain = ctx.toolchains["//csharp:toolchain_type"].csharp_info
    analyzers = toolchain.net_analyzers.to_list()
    refs = toolchain.ref_pack.to_list()
    worker_files = toolchain.csc_worker_files.to_list()
    worker_dll = [f for f in worker_files if f.basename == "CscWorker.dll"]
    roslyn = [f for f in worker_files if f.basename == "Microsoft.CodeAnalysis.dll"]

    # One "<kind> <rlocation path>" per line, so the test can find each file in runfiles.
    manifest = ctx.actions.declare_file(ctx.label.name + ".txt")
    ctx.actions.write(manifest, "".join(
        ["dotnet %s\n" % _rlocation(toolchain.dotnet_muxer)] +
        ["worker %s\n" % _rlocation(f) for f in worker_dll] +
        ["analyzer %s\n" % _rlocation(f) for f in analyzers] +
        ["roslyn %s\n" % _rlocation(f) for f in roslyn] +
        ["ref %s\n" % _rlocation(f) for f in refs if f.extension == "dll"],
    ))
    return [DefaultInfo(
        files = depset([manifest]),
        runfiles = ctx.runfiles(
            files = [manifest, toolchain.dotnet_muxer] + analyzers,
            transitive_files = depset(transitive = [toolchain.csc_worker_files, toolchain.ref_pack]),
        ),
    )]

worker_files = rule(
    implementation = _worker_files_impl,
    toolchains = ["//csharp:toolchain_type"],
)
