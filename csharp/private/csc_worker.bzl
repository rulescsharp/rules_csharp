"""Builds CscWorker.dll with the csc of the SDK it runs on."""

load(":toolchain_impl.bzl", "SEALED_DOTNET_ENV")

_RUNTIMECONFIG = """{
  "runtimeOptions": {
    "tfm": "net8.0",
    "rollForward": "LatestMajor",
    "framework": {
      "name": "Microsoft.NETCore.App",
      "version": "8.0.0"
    }
  }
}
"""

def _csc_worker_impl(ctx):
    dll = ctx.actions.declare_file(ctx.label.name + "/CscWorker.dll")
    runtimeconfig = ctx.actions.declare_file(ctx.label.name + "/CscWorker.runtimeconfig.json")
    ctx.actions.write(runtimeconfig, _RUNTIMECONFIG)

    # The reference list can pass the Windows command line limit, so it goes in a response file.
    # csc reads -noconfig only from the command line and ignores it in a response file with CS2023.
    args = ctx.actions.args()
    args.use_param_file("@%s", use_always = True)
    args.set_param_file_format("multiline")
    args.add_all(["-target:exe", "-nostdlib+", "-deterministic+", "-nullable:enable", "-nologo"])
    args.add(dll, format = "-out:%s")
    args.add_all(ctx.files.refs, format_each = "-reference:%s")
    args.add(ctx.file.src)

    dotnet = ctx.file.dotnet
    env = dict(SEALED_DOTNET_ENV)
    env["DOTNET_ROOT"] = dotnet.dirname
    ctx.actions.run(
        outputs = [dll],
        inputs = depset([ctx.file.src, ctx.file.csc_dll] + ctx.files.refs, transitive = [depset(ctx.files.compiler_files)]),
        executable = dotnet,
        arguments = ["exec", ctx.file.csc_dll.path, "-noconfig", args],
        mnemonic = "CSharpCompileWorker",
        progress_message = "Compiling CscWorker for %{label}",
        use_default_shell_env = False,
        env = env,
    )
    return [DefaultInfo(files = depset([dll]), runfiles = ctx.runfiles([runtimeconfig]))]

csc_worker = rule(
    doc = "CscWorker.dll and its runtimeconfig.json. The target sets exec_compatible_with to the SDK's platform.",
    implementation = _csc_worker_impl,
    attrs = {
        "compiler_files": attr.label_list(allow_files = True, doc = "The dotnet runtime and Roslyn files csc.dll runs with."),
        "csc_dll": attr.label(allow_single_file = True, mandatory = True),
        "dotnet": attr.label(allow_single_file = True, mandatory = True),
        "refs": attr.label_list(allow_files = [".dll"], mandatory = True),
        "src": attr.label(allow_single_file = [".cs"], default = Label("//csharp/private/tools:CscWorker.cs")),
    },
)
