load("@bazel_skylib//lib:unittest.bzl", "analysistest", "asserts", "unittest")
load("@dotnet_toolchains//:defs.bzl", "SUPPORTS_PATH_MAPPING")
load("//csharp:defs.bzl", "CSharpInfo", "csharp_common")
load("//csharp/private:common.bzl", "base64")
load("//csharp/private:quirks.bzl", "QUIRKS")

def _abi_refout_action_test_impl(ctx):
    env = analysistest.begin(ctx)

    actions = analysistest.target_actions(env)
    compile_actions = [a for a in actions if a.mnemonic == "CSharpCompile"]
    asserts.equals(env, 1, len(compile_actions))

    compile_action = compile_actions[0]
    input_basenames = [f.basename for f in compile_action.inputs.to_list()]

    # lib_a.ref.dll is an input
    asserts.true(
        env,
        "lib_a.ref.dll" in input_basenames,
        "Expected lib_a.ref.dll in compile inputs, got: %s" % input_basenames,
    )

    # lib_a.dll is not an input
    asserts.false(
        env,
        "lib_a.dll" in input_basenames,
        "Expected lib_a.dll to be absent from compile inputs, but found in: %s" % input_basenames,
    )

    return analysistest.end(env)

abi_refout_action_test = analysistest.make(_abi_refout_action_test_impl)

def _friend_ref_action_test_impl(ctx):
    env = analysistest.begin(ctx)

    compile_actions = [a for a in analysistest.target_actions(env) if a.mnemonic == "CSharpCompile"]
    asserts.equals(env, 1, len(compile_actions))
    inputs = [f.short_path for f in compile_actions[0].inputs.to_list()]
    has = lambda suffix: len([p for p in inputs if p.endswith("/" + suffix)]) > 0
    asserts.true(env, has(ctx.attr.expected_ref), "Expected %s in compile inputs, got: %s" % (ctx.attr.expected_ref, inputs))
    asserts.false(env, has(ctx.attr.unexpected_ref), "Expected %s absent from compile inputs, got: %s" % (ctx.attr.unexpected_ref, inputs))

    return analysistest.end(env)

friend_ref_action_test = analysistest.make(
    _friend_ref_action_test_impl,
    attrs = {
        "expected_ref": attr.string(mandatory = True),
        "unexpected_ref": attr.string(mandatory = True),
    },
)

def _cross_windows_action_test_impl(ctx):
    env = analysistest.begin(ctx)

    actions = analysistest.target_actions(env)
    compile_actions = [a for a in actions if a.mnemonic == "CSharpCompile"]
    asserts.equals(env, 1, len(compile_actions))
    compile_action = compile_actions[0]

    # uses host csc.dll
    compile_input_basenames = [f.basename for f in compile_action.inputs.to_list()]
    asserts.true(
        env,
        "csc.dll" in compile_input_basenames,
        "Expected host csc.dll in compile inputs",
    )

    # uses target apphost.exe template
    patch_actions = [a for a in actions if a.mnemonic == "CSharpAppHostPatch"]
    asserts.equals(env, 1, len(patch_actions))
    patch_action = patch_actions[0]

    pack = ctx.attr.pack_platform + "/"
    patch_inputs = [f.path for f in patch_action.inputs.to_list() if f.basename == "apphost.exe"]
    asserts.true(
        env,
        [f for f in patch_inputs if pack in f],
        "Expected the apphost.exe template of the %s runtime pack, got: %s" % (ctx.attr.pack_platform, patch_inputs),
    )

    patch_outputs = [f.basename for f in patch_action.outputs.to_list()]
    asserts.true(
        env,
        any([out.endswith(".exe") for out in patch_outputs]),
        "Expected .exe output for Windows binary, got: %s" % patch_outputs,
    )

    # The apphost loads the app from its own directory, so it runs without a runfiles tree
    asserts.true(
        env,
        "--assembly-name=cross_app_\\cross_app.dll" in patch_action.argv,
        "Expected the apphost to point into cross_app_\\, got: %s" % patch_action.argv,
    )

    # The apphost searches only <app dir>\dotnet, with no "..", since Windows resolves ".." from the
    # bazel-bin path without following the junction. The runtime is one directory output, linked
    # from the runtime pack's source files by the patcher, because a link to a generated tree fails
    # when a cache leaves that tree undownloaded.
    asserts.true(
        env,
        "--app-relative-dotnet=dotnet" in patch_action.argv,
        "Expected the apphost to search cross_app_\\dotnet only, got: %s" % patch_action.argv,
    )
    target = analysistest.target_under_test(env)
    outputs = [f for f in target[DefaultInfo].files.to_list() if "cross_app_/dotnet" in f.short_path]
    asserts.equals(env, ["tests/analysis/cross_app_/dotnet"], [f.short_path for f in outputs])
    asserts.true(env, outputs[0].is_directory, "Expected the runtime as a directory output")
    tree_actions = [a for a in actions if a.mnemonic == "CSharpRuntimeTree"]
    asserts.equals(env, 1, len(tree_actions))
    tree_action = tree_actions[0]
    asserts.equals(env, [outputs[0]], tree_action.outputs.to_list())
    asserts.true(env, "--link-tree=" + outputs[0].path in tree_action.argv, "Expected the patcher to fill the tree, got: %s" % tree_action.argv)
    sources = [f for f in tree_action.inputs.to_list() if pack in f.path and f.is_source]
    asserts.true(env, [f for f in sources if "/host/fxr/" in f.path], "Expected hostfxr of the Windows runtime pack")
    asserts.true(env, [f for f in sources if "/shared/Microsoft.NETCore.App/" in f.path], "Expected the shared framework of the Windows runtime pack")
    asserts.equals(env, [], [f for f in tree_action.inputs.to_list() if "AspNetCore" in f.path and pack in f.path], "Expected only the frameworks the app references")

    # bazel run reaches the runtime from <exe>.runfiles and from <exe>.runfiles/<workspace>
    exe = target[DefaultInfo].files_to_run.executable
    dotnet_root = target[RunEnvironmentInfo].environment["DOTNET_ROOT"]
    up = ctx.workspace_name + "/" + "../" * (len(exe.path.split("/")) + 1)
    asserts.true(
        env,
        dotnet_root.startswith(up + "external/") and "dotnet_runtime_" in dotnet_root and "windows" in dotnet_root,
        "Expected DOTNET_ROOT to go from the run directory up to the Windows runtime, got: %s" % dotnet_root,
    )

    return analysistest.end(env)

cross_windows_action_test = analysistest.make(
    _cross_windows_action_test_impl,
    attrs = {"pack_platform": attr.string(default = "windows_x86_64")},
    config_settings = {
        "//command_line_option:platforms": str(Label("//csharp/constraints:windows_x64_platform")),
    },
)

cross_windows_arm64_action_test = analysistest.make(
    _cross_windows_action_test_impl,
    attrs = {"pack_platform": attr.string(default = "windows_arm64")},
    config_settings = {
        "//command_line_option:platforms": str(Label("//csharp/constraints:windows_arm64_platform")),
    },
)

def _cross_linux_action_test_impl(ctx):
    env = analysistest.begin(ctx)

    actions = analysistest.target_actions(env)
    compile_actions = [a for a in actions if a.mnemonic == "CSharpCompile"]
    asserts.equals(env, 1, len(compile_actions))
    compile_action = compile_actions[0]

    # uses host csc.dll
    compile_input_basenames = [f.basename for f in compile_action.inputs.to_list()]
    asserts.true(
        env,
        "csc.dll" in compile_input_basenames,
        "Expected host csc.dll in compile inputs",
    )

    # uses Linux apphost template (non-.exe)
    patch_actions = [a for a in actions if a.mnemonic == "CSharpAppHostPatch"]
    asserts.equals(env, 1, len(patch_actions))
    patch_action = patch_actions[0]

    patch_inputs = [f.basename for f in patch_action.inputs.to_list()]
    asserts.true(
        env,
        "apphost" in patch_inputs,
        "Expected Linux apphost template in AppHostPatch inputs, got: %s" % patch_inputs,
    )

    patch_outputs = [f.basename for f in patch_action.outputs.to_list()]
    asserts.false(
        env,
        any([out.endswith(".exe") for out in patch_outputs]),
        "Expected non-.exe output for Linux binary, got: %s" % patch_outputs,
    )

    return analysistest.end(env)

cross_linux_action_test = analysistest.make(
    _cross_linux_action_test_impl,
    config_settings = {
        "//command_line_option:platforms": str(Label("//csharp/constraints:linux_x64_platform")),
    },
)

def _sdk_repo(f):
    # The extension names SDK repos dotnet_exec_<version>_<platform>; the canonical name adds a prefix.
    repo = f.owner.repo_name if f.owner else ""
    i = repo.find("dotnet_exec_")
    return repo[i:] if i >= 0 else None

def _compile_reads_exec_sdk_only_test_impl(ctx):
    env = analysistest.begin(ctx)

    compile_actions = [a for a in analysistest.target_actions(env) if a.mnemonic == "CSharpCompile"]
    asserts.equals(env, 1, len(compile_actions))
    inputs = compile_actions[0].inputs.to_list()
    csc = [f for f in inputs if f.basename == "csc.dll"]
    asserts.equals(env, 1, len(csc), "Expected one csc.dll in compile inputs")
    exec_repo = _sdk_repo(csc[0])

    # The compiler and the reference assemblies don't depend on the target RID, so a cross build
    # shouldn't read, and so shouldn't fetch, the target platform's SDK. The reference packs come from
    # repositories of their own, so no SDK's packs are read either.
    other = {}
    for f in inputs:
        repo = _sdk_repo(f)
        if repo and (repo != exec_repo or "/packs/" in f.short_path):
            other.setdefault(repo, []).append(f.short_path)
    asserts.equals(
        env,
        {},
        {repo: "%d files, such as %s" % (len(paths), paths[0]) for repo, paths in other.items()},
        "Expected compile inputs only from the exec SDK %s and no SDK packs" % exec_repo,
    )

    return analysistest.end(env)

compile_reads_exec_sdk_only_test = analysistest.make(
    _compile_reads_exec_sdk_only_test_impl,
    config_settings = {
        "//command_line_option:platforms": str(Label("//csharp/constraints:linux_arm64_platform")),
    },
)

def _newest_exec_sdk_only_test_impl(ctx):
    env = analysistest.begin(ctx)
    target = analysistest.target_under_test(env)

    # Like dotnet build, every target framework compiles and tests with the newest SDK, so a build
    # that targets several .NET versions fetches one SDK per exec platform.
    files = target[DefaultInfo].default_runfiles.files.to_list() + [f for a in analysistest.target_actions(env) for f in a.inputs.to_list()]
    newest = "dotnet_exec_%s_" % ctx.attr.newest.replace(".", "_")
    sdks = {_sdk_repo(f): None for f in files if _sdk_repo(f)}
    asserts.true(env, [r for r in sdks if r.startswith(newest)], "Expected files of the newest SDK %s*" % newest)
    asserts.equals(env, [], sorted([r for r in sdks if not r.startswith(newest)]), "Expected no SDK but %s*" % newest)

    return analysistest.end(env)

newest_exec_sdk_only_test = analysistest.make(
    _newest_exec_sdk_only_test_impl,
    attrs = {"newest": attr.string(mandatory = True)},
)

def _repo(f):
    # The canonical name of an extension repo ends in the name the extension gave it.
    return f.owner.repo_name.replace("~", "+").rpartition("+")[2] if f.owner else ""

def _cross_app_reads_target_runtime_test_impl(ctx):
    env = analysistest.begin(ctx)
    actions = analysistest.target_actions(env)
    target = analysistest.target_under_test(env)
    rid = ctx.attr.rid
    suffix = "_" + rid

    # The apphost comes from the target's Host pack, the runtime and the dotnet in the app directory from the target's runtime.
    patch = [a for a in actions if a.mnemonic == "CSharpAppHostPatch"][0]
    apphosts = [_repo(f) for f in patch.inputs.to_list() if f.basename == "apphost"]
    asserts.equals(env, 1, len(apphosts), "Expected one apphost template")
    asserts.true(env, apphosts[0].startswith("dotnet_apphost_") and apphosts[0].endswith(suffix), "Expected the %s apphost, got: %s" % (rid, apphosts))

    tree = [a for a in actions if a.mnemonic == "CSharpRuntimeTree"][0]
    target_files = [f for f in tree.inputs.to_list() if _repo(f).endswith(suffix)]
    asserts.true(env, [f for f in target_files if "/host/fxr/" in f.path], "Expected the %s hostfxr" % rid)
    asserts.true(env, [f for f in target_files if f.basename == "dotnet"], "Expected the %s dotnet in the app directory" % rid)
    asserts.equals(env, [], sorted({_repo(f): None for f in target_files if not _repo(f).startswith("dotnet_runtime_")}.keys()), "Expected the runtime only from dotnet_runtime_*%s" % suffix)
    runfiles = target[DefaultInfo].default_runfiles.files.to_list()
    asserts.true(env, [f for f in runfiles if f.basename == "dotnet" and _repo(f).startswith("dotnet_runtime_") and _repo(f).endswith(suffix)], "Expected the %s dotnet in the runfiles" % rid)

    # Nothing reads the target platform's SDK, so a cross build doesn't fetch it.
    files = runfiles + [f for a in actions for f in a.inputs.to_list()]
    sdk = sorted({_repo(f): None for f in files if _repo(f).startswith("dotnet_exec_") and _repo(f).endswith(suffix)}.keys())
    asserts.equals(env, [], sdk, "Expected no file of the %s SDK" % rid)

    return analysistest.end(env)

cross_app_reads_target_runtime_test = analysistest.make(
    _cross_app_reads_target_runtime_test_impl,
    attrs = {"rid": attr.string(default = "linux_arm64")},
    config_settings = {
        "//command_line_option:platforms": str(Label("//csharp/constraints:linux_arm64_platform")),
    },
)

cross_app_reads_target_runtime_linux_x64_test = analysistest.make(
    _cross_app_reads_target_runtime_test_impl,
    attrs = {"rid": attr.string(default = "linux_x86_64")},
    config_settings = {
        "//command_line_option:platforms": str(Label("//csharp/constraints:linux_x64_platform")),
    },
)

def _csc_worker_action_test_impl(ctx):
    env = analysistest.begin(ctx)

    actions = analysistest.target_actions(env)
    compile_actions = [a for a in actions if a.mnemonic == "CSharpCompile"]
    asserts.equals(env, 1, len(compile_actions))
    compile_action = compile_actions[0]

    argv = compile_action.argv
    asserts.true(
        env,
        argv[1] == "exec" and argv[2].endswith("/csc_worker/CscWorker.dll"),
        "Expected dotnet exec of the built CscWorker.dll, got: %s" % argv,
    )
    asserts.true(
        env,
        "--persistent_worker" in compile_action.argv,
        "Expected --persistent_worker in compile action arguments",
    )

    return analysistest.end(env)

csc_worker_action_test = analysistest.make(_csc_worker_action_test_impl)

_PathMappingInfo = provider(doc = "supports_path_mapping of the resolved C# toolchain.", fields = ["supports_path_mapping"])

def _resolved_path_mapping_impl(ctx):
    return [_PathMappingInfo(supports_path_mapping = ctx.toolchains[Label("//csharp:toolchain_type")].csharp_info.supports_path_mapping)]

resolved_path_mapping = rule(
    implementation = _resolved_path_mapping_impl,
    toolchains = [Label("//csharp:toolchain_type")],
)

def _toolchain_path_mapping_test_impl(ctx):
    env = analysistest.begin(ctx)

    # Compiles carry supports-path-mapping exactly when this is True, which the CI step checks with aquery.
    asserts.equals(env, SUPPORTS_PATH_MAPPING, analysistest.target_under_test(env)[_PathMappingInfo].supports_path_mapping)

    return analysistest.end(env)

toolchain_path_mapping_test = analysistest.make(_toolchain_path_mapping_test_impl)

def _web_sdk_action_test_impl(ctx):
    env = analysistest.begin(ctx)

    actions = analysistest.target_actions(env)
    compile_actions = [a for a in actions if a.mnemonic == "CSharpCompile"]
    asserts.equals(env, 1, len(compile_actions))
    compile_action = compile_actions[0]

    input_paths = [f.path for f in compile_action.inputs.to_list()]
    asserts.true(
        env,
        any(["Microsoft.AspNetCore.App.Ref" in p for p in input_paths]),
        "Expected Microsoft.AspNetCore.App.Ref reference assemblies in compile inputs, got: %s" % input_paths,
    )

    return analysistest.end(env)

web_sdk_action_test = analysistest.make(_web_sdk_action_test_impl)

def _msbuild_parity_action_test_impl(ctx):
    env = analysistest.begin(ctx)

    actions = analysistest.target_actions(env)
    compile_actions = [a for a in actions if a.mnemonic == "CSharpCompile"]
    asserts.equals(env, 1, len(compile_actions))
    compile_action = compile_actions[0]

    input_basenames = [f.basename for f in compile_action.inputs.to_list()]
    asserts.true(
        env,
        any([b.endswith(".GlobalUsings.g.cs") for b in input_basenames]),
        "Expected *.GlobalUsings.g.cs in compile inputs, got: %s" % input_basenames,
    )
    asserts.true(
        env,
        any([b.endswith(".AssemblyInfo.g.cs") for b in input_basenames]),
        "Expected *.AssemblyInfo.g.cs in compile inputs, got: %s" % input_basenames,
    )

    return analysistest.end(env)

msbuild_parity_action_test = analysistest.make(_msbuild_parity_action_test_impl)

def _hermetic_sandbox_action_test_impl(ctx):
    env = analysistest.begin(ctx)

    actions = analysistest.target_actions(env)
    compile_actions = [a for a in actions if a.mnemonic == "CSharpCompile"]
    asserts.equals(env, 1, len(compile_actions))
    compile_action = compile_actions[0]

    action_env = compile_action.env
    asserts.equals(env, "0", action_env.get("DOTNET_MULTILEVEL_LOOKUP"))
    asserts.equals(env, "1", action_env.get("DOTNET_SKIP_FIRST_TIME_EXPERIENCE"))
    asserts.equals(env, "1", action_env.get("DOTNET_CLI_TELEMETRY_OPTOUT"))
    asserts.equals(env, "1", action_env.get("DOTNET_NOLOGO"))
    asserts.equals(env, "0", action_env.get("VBCSCOMPILER_TTL"))
    asserts.equals(env, "1", action_env.get("MSBUILDDISABLENODEREUSE"))
    asserts.equals(env, "1", action_env.get("DOTNET_SYSTEM_GLOBALIZATION_INVARIANT"))
    asserts.equals(env, ".dotnet_scratch", action_env.get("DOTNET_CLI_HOME"))
    asserts.false(
        env,
        action_env.get("DOTNET_ROOT", "").startswith("/"),
        "Expected DOTNET_ROOT to be relative path, got: %s" % action_env.get("DOTNET_ROOT"),
    )

    return analysistest.end(env)

hermetic_sandbox_action_test = analysistest.make(_hermetic_sandbox_action_test_impl)

def _target_framework_action_test_impl(ctx):
    env = analysistest.begin(ctx)

    compile_actions = [a for a in analysistest.target_actions(env) if a.mnemonic == "CSharpCompile"]
    asserts.equals(env, 1, len(compile_actions))
    pack_dirs = {f.dirname: None for f in compile_actions[0].inputs.to_list() if "/Microsoft.NETCore.App.Ref/" in f.path}
    want = "/ref/" + ctx.attr.expected_tfm
    ref_dirs = [d for d in pack_dirs if "/analyzers/" not in d]
    asserts.true(
        env,
        ref_dirs and all([d.endswith(want) for d in ref_dirs]),
        "Expected only %s reference assemblies, got: %s" % (want, ref_dirs),
    )

    # The generators come from the same targeting pack as the reference assemblies.
    pack_root = ref_dirs[0].removesuffix(want).removesuffix("/ref") if ref_dirs else ""
    analyzer_dirs = [d for d in pack_dirs if "/analyzers/" in d]
    asserts.equals(env, [pack_root + "/analyzers/dotnet/cs"], analyzer_dirs)
    aspnet = [f.path for f in compile_actions[0].inputs.to_list() if "/Microsoft.AspNetCore.App.Ref/" in f.path]
    asserts.equals(env, [], aspnet)
    generators = [
        a.rpartition("/")[2]
        for a in compile_actions[0].argv
        if a.startswith("-analyzer:")
    ]
    for want_generator in ["System.Text.RegularExpressions.Generator.dll", "Microsoft.Interop.LibraryImportGenerator.dll", "System.Text.Json.SourceGeneration.dll"]:
        asserts.true(env, want_generator in generators, "Expected -analyzer for %s, got: %s" % (want_generator, generators))

    return analysistest.end(env)

target_framework_action_test = analysistest.make(
    _target_framework_action_test_impl,
    attrs = {"expected_tfm": attr.string(mandatory = True)},
)

def _older_csharp_info_impl(ctx):
    info = ctx.attr.lib[CSharpInfo]
    return [CSharpInfo(
        target_framework = info.target_framework,
        compile_ref = info.compile_ref,
        runtime_dll = info.runtime_dll,
        pdb = info.pdb,
        transitive_compile_refs = info.transitive_compile_refs,
        transitive_runtime_dlls = info.transitive_runtime_dlls,
        transitive_native_libs = info.transitive_native_libs,
    )]

# Rewraps a library's CSharpInfo with only the fields 0.4.0 had, like a rule written against it.
older_csharp_info = rule(
    implementation = _older_csharp_info_impl,
    attrs = {"lib": attr.label(providers = [CSharpInfo], mandatory = True)},
)

def _older_csharp_info_dep_test_impl(ctx):
    env = analysistest.begin(ctx)
    asserts.true(env, CSharpInfo in analysistest.target_under_test(env))
    return analysistest.end(env)

older_csharp_info_dep_test = analysistest.make(_older_csharp_info_dep_test_impl)

def _written_content(actions, suffix):
    for a in actions:
        if a.mnemonic == "FileWrite" and a.outputs.to_list()[0].basename.endswith(suffix):
            return a.content
    return None

def _framework_reference_action_test_impl(ctx):
    env = analysistest.begin(ctx)

    target = analysistest.target_under_test(env)
    asserts.equals(env, ["Microsoft.AspNetCore.App"], target[CSharpInfo].framework_references.to_list())

    actions = analysistest.target_actions(env)
    compile_actions = [a for a in actions if a.mnemonic == "CSharpCompile"]
    asserts.equals(env, 1, len(compile_actions))
    input_paths = [f.path for f in compile_actions[0].inputs.to_list()]
    asserts.true(
        env,
        any(["Microsoft.AspNetCore.App.Ref" in p for p in input_paths]),
        "Expected the ASP.NET Core reference assemblies from the library in compile inputs, got: %s" % input_paths,
    )

    # dotnet build leaves these two off unless the app is trimmed.
    analyzers = [a.rpartition("/")[2] for a in compile_actions[0].argv if a.startswith("-analyzer:")]
    asserts.true(env, "Microsoft.Extensions.Logging.Generators.dll" in analyzers, "Expected the logging generator, got: %s" % analyzers)
    for off in ["Microsoft.AspNetCore.Http.RequestDelegateGenerator.dll", "Microsoft.Extensions.Configuration.Binder.SourceGeneration.dll"]:
        asserts.false(env, off in analyzers, "Expected no %s, got: %s" % (off, analyzers))

    runtimeconfig = _written_content(actions, ".runtimeconfig.json")
    asserts.true(
        env,
        runtimeconfig and '"name": "Microsoft.NETCore.App"' in runtimeconfig and '"name": "Microsoft.AspNetCore.App"' in runtimeconfig,
        "Expected runtimeconfig.json to list both shared frameworks, got: %s" % runtimeconfig,
    )

    return analysistest.end(env)

framework_reference_action_test = analysistest.make(_framework_reference_action_test_impl)

def _runtimeconfig_action_test_impl(ctx):
    env = analysistest.begin(ctx)

    runtimeconfig = _written_content(analysistest.target_actions(env), ".runtimeconfig.json")
    asserts.equals(env, ctx.attr.server_gc, '"System.GC.Server": true' in runtimeconfig, "System.GC.Server in: %s" % runtimeconfig)
    for key, value in QUIRKS.runtime_config.properties.items():
        entry = '"%s": %s' % (key, json.encode(value))
        asserts.true(env, entry in runtimeconfig, "Expected %s in: %s" % (entry, runtimeconfig))
    asserts.false(env, "rollForward" in runtimeconfig, "Expected the default roll forward, got: %s" % runtimeconfig)

    return analysistest.end(env)

runtimeconfig_action_test = analysistest.make(
    _runtimeconfig_action_test_impl,
    attrs = {"server_gc": attr.bool()},
)

def _runtime_config_options_action_test_impl(ctx):
    env = analysistest.begin(ctx)

    runtimeconfig = _written_content(analysistest.target_actions(env), ".runtimeconfig.json")
    for entry in ['"System.GC.Server": false', '"System.Globalization.Invariant": true', '"System.Threading.ThreadPool.MinThreads": 4']:
        asserts.true(env, entry in runtimeconfig, "Expected %s in: %s" % (entry, runtimeconfig))

    return analysistest.end(env)

runtime_config_options_action_test = analysistest.make(_runtime_config_options_action_test_impl)

def _test_invariant_default_action_test_impl(ctx):
    env = analysistest.begin(ctx)

    # Tests default to invariant mode in both the test environment and the runner, unless the runtime config sets it.
    target = analysistest.target_under_test(env)
    test_env = target[RunEnvironmentInfo].environment
    runner = _written_content(analysistest.target_actions(env), ("_runner.sh", "_runner.bat"))
    if ctx.attr.invariant_default:
        asserts.equals(env, "1", test_env.get("DOTNET_SYSTEM_GLOBALIZATION_INVARIANT"))
        asserts.true(env, "DOTNET_SYSTEM_GLOBALIZATION_INVARIANT" in runner, "Expected the invariant default in: %s" % runner)
    else:
        asserts.false(env, "DOTNET_SYSTEM_GLOBALIZATION_INVARIANT" in test_env, "Expected no invariant default, got: %s" % test_env)
        asserts.false(env, "DOTNET_SYSTEM_GLOBALIZATION_INVARIANT" in runner, "Expected no invariant default in: %s" % runner)

    return analysistest.end(env)

test_invariant_default_action_test = analysistest.make(
    _test_invariant_default_action_test_impl,
    attrs = {"invariant_default": attr.bool()},
)

def _worker_sdk_action_test_impl(ctx):
    env = analysistest.begin(ctx)

    usings = _written_content(analysistest.target_actions(env), ".GlobalUsings.g.cs")
    for ns in ["Microsoft.Extensions.Configuration", "Microsoft.Extensions.DependencyInjection", "Microsoft.Extensions.Hosting", "Microsoft.Extensions.Logging"]:
        asserts.true(env, "global using global::%s;" % ns in usings, "Expected a global using for %s, got: %s" % (ns, usings))
    asserts.false(env, "Microsoft.AspNetCore" in usings, "Expected no ASP.NET Core usings for the Worker SDK, got: %s" % usings)

    return analysistest.end(env)

worker_sdk_action_test = analysistest.make(_worker_sdk_action_test_impl)

def _http_json_using_action_test_impl(ctx):
    env = analysistest.begin(ctx)

    usings = _written_content(analysistest.target_actions(env), ".GlobalUsings.g.cs")
    asserts.equals(env, ctx.attr.count, usings.count("global using global::System.Net.Http.Json;\n"), usings)

    return analysistest.end(env)

http_json_using_action_test = analysistest.make(
    _http_json_using_action_test_impl,
    attrs = {"count": attr.int(mandatory = True)},
)

def _usings_action_test_impl(ctx):
    env = analysistest.begin(ctx)

    usings = _written_content(analysistest.target_actions(env), ".GlobalUsings.g.cs")
    asserts.equals(env, "// <auto-generated/>\nglobal using global::System;\nglobal using global::System.Text;\n", usings)

    return analysistest.end(env)

usings_action_test = analysistest.make(_usings_action_test_impl)

def _expect_failure_test_impl(ctx):
    env = analysistest.begin(ctx)
    asserts.expect_failure(env, ctx.attr.message)
    return analysistest.end(env)

expect_failure_test = analysistest.make(
    _expect_failure_test_impl,
    attrs = {"message": attr.string(mandatory = True)},
    expect_failure = True,
)

# Linux on RISC-V has no .NET SDK toolchain.
no_sdk_platform_failure_test = analysistest.make(
    _expect_failure_test_impl,
    attrs = {"message": attr.string(mandatory = True)},
    config_settings = {
        "//command_line_option:platforms": str(Label("//tests/analysis:linux_riscv64_platform")),
        str(Label("//csharp/settings:target_framework")): "net10.0",
    },
    expect_failure = True,
)

# net7.0 has no SDK in DOTNET_ARTIFACTS, so no toolchain matches it.
no_sdk_framework_failure_test = analysistest.make(
    _expect_failure_test_impl,
    attrs = {"message": attr.string(mandatory = True)},
    config_settings = {
        str(Label("//csharp/settings:target_framework")): "net7.0",
    },
    expect_failure = True,
)

def _analyzes_test_impl(ctx):
    env = analysistest.begin(ctx)
    return analysistest.end(env)

analyzes_test = analysistest.make(_analyzes_test_impl)

def _output_assembly_action_test_impl(ctx):
    env = analysistest.begin(ctx)

    actions = analysistest.target_actions(env)
    compile_actions = [a for a in actions if a.mnemonic == "CSharpCompile"]
    asserts.equals(env, 1, len(compile_actions))
    outputs = sorted([f.basename for f in compile_actions[0].outputs.to_list()])
    asserts.equals(env, ["Contoso.App.dll", "Contoso.App.pdb", "Contoso.App.ref.dll"], outputs)

    input_basenames = [f.basename for f in compile_actions[0].inputs.to_list()]
    asserts.true(env, "Contoso.Greeting.ref.dll" in input_basenames, "Expected the renamed library in compile inputs, got: %s" % input_basenames)

    assembly_info = _written_content(actions, ".AssemblyInfo.g.cs")
    asserts.true(env, 'AssemblyTitle("Contoso.App")' in assembly_info, "Expected the assembly title to follow output_assembly, got: %s" % assembly_info)

    asserts.true(env, _written_content(actions, "Contoso.App.runtimeconfig.json") != None, "Expected Contoso.App.runtimeconfig.json")
    deps_json = _written_content(actions, "Contoso.App.deps.json")
    asserts.true(
        env,
        deps_json and '"Contoso.App/1.0.0"' in deps_json and '"Contoso.Greeting.dll"' in deps_json,
        "Expected deps.json to name both renamed assemblies, got: %s" % deps_json,
    )

    target = analysistest.target_under_test(env)
    exe = target[DefaultInfo].files_to_run.executable
    asserts.true(env, exe.basename in ("renamed_app", "renamed_app.exe"), "Expected the executable to keep the target name, got: %s" % exe.basename)

    patch_actions = [a for a in actions if a.mnemonic == "CSharpAppHostPatch"]
    asserts.true(
        env,
        [arg for arg in patch_actions[0].argv if arg.endswith("Contoso.App.dll")],
        "Expected the apphost to load Contoso.App.dll, got: %s" % patch_actions[0].argv,
    )

    return analysistest.end(env)

output_assembly_action_test = analysistest.make(_output_assembly_action_test_impl)

def _editorconfig_action_test_impl(ctx):
    env = analysistest.begin(ctx)

    compile_actions = [a for a in analysistest.target_actions(env) if a.mnemonic == "CSharpCompile"]
    asserts.equals(env, 1, len(compile_actions))
    compile_action = compile_actions[0]

    path = "tests/integration/editorconfig/.editorconfig"
    asserts.true(env, "-analyzerconfig:" + path in compile_action.argv, "Expected -analyzerconfig:%s, got: %s" % (path, compile_action.argv))
    asserts.true(
        env,
        path in [f.short_path for f in compile_action.inputs.to_list()],
        "Expected %s in compile inputs" % path,
    )

    return analysistest.end(env)

editorconfig_action_test = analysistest.make(_editorconfig_action_test_impl)

def _additional_files_action_test_impl(ctx):
    env = analysistest.begin(ctx)

    # The compile and the public reference assembly compile both pass the file and take it as an input.
    path = "tests/integration/additional_files/greeting.txt"
    for mnemonic in ["CSharpCompile", "CSharpPublicRef"]:
        actions = [a for a in analysistest.target_actions(env) if a.mnemonic == mnemonic]
        asserts.equals(env, 1, len(actions))
        asserts.true(env, "-additionalfile:" + path in actions[0].argv, "Expected -additionalfile:%s in %s, got: %s" % (path, mnemonic, actions[0].argv))
        asserts.true(
            env,
            path in [f.short_path for f in actions[0].inputs.to_list()],
            "Expected %s in %s inputs" % (path, mnemonic),
        )

    return analysistest.end(env)

additional_files_action_test = analysistest.make(_additional_files_action_test_impl)

def _compilation_mode_action_test_impl(ctx):
    env = analysistest.begin(ctx)

    actions = analysistest.target_actions(env)
    compile_actions = [a for a in actions if a.mnemonic == "CSharpCompile"]
    asserts.equals(env, 1, len(compile_actions))
    argv = compile_actions[0].argv
    for flag in ctx.attr.expected_flags:
        asserts.true(env, flag in argv, "Expected %s, got: %s" % (flag, argv))
    for flag in ctx.attr.unexpected_flags:
        asserts.false(env, flag in argv, "Expected no %s, got: %s" % (flag, argv))
    assembly_info = _written_content(actions, ".AssemblyInfo.g.cs") or ""
    for line in ctx.attr.expected_assembly_info:
        asserts.true(env, line in assembly_info, "Expected %s in the assembly info, got: %s" % (line, assembly_info))

    return analysistest.end(env)

_COMPILATION_MODE_TEST_ATTRS = {
    "expected_assembly_info": attr.string_list(),
    "expected_flags": attr.string_list(),
    "unexpected_flags": attr.string_list(),
}

compilation_mode_action_test = analysistest.make(
    _compilation_mode_action_test_impl,
    attrs = _COMPILATION_MODE_TEST_ATTRS,
    config_settings = {"//command_line_option:compilation_mode": "fastbuild"},
)

opt_compilation_mode_action_test = analysistest.make(
    _compilation_mode_action_test_impl,
    attrs = _COMPILATION_MODE_TEST_ATTRS,
    config_settings = {"//command_line_option:compilation_mode": "opt"},
)

def _additional_compiler_options_action_test_impl(ctx):
    env = analysistest.begin(ctx)

    compile_actions = [a for a in analysistest.target_actions(env) if a.mnemonic == "CSharpCompile"]
    asserts.equals(env, 1, len(compile_actions))
    argv = compile_actions[0].argv
    asserts.true(env, "-checked+" in argv, "Expected -checked+, got: %s" % argv)

    return analysistest.end(env)

additional_compiler_options_action_test = analysistest.make(_additional_compiler_options_action_test_impl)

def _reference_aliases_action_test_impl(ctx):
    env = analysistest.begin(ctx)

    # "global,LibA" passes the reference once in the global namespace and once under the alias.
    compile_actions = [a for a in analysistest.target_actions(env) if a.mnemonic == "CSharpCompile"]
    asserts.equals(env, 1, len(compile_actions))
    refs = [arg for arg in compile_actions[0].argv if arg.startswith("-reference:") and arg.endswith("/lib_a.ref.dll")]
    asserts.equals(env, 2, len(refs), "Expected two references to lib_a, got: %s" % refs)
    asserts.true(env, refs[0].startswith("-reference:bazel-out/"), "Expected a global reference first, got: %s" % refs)
    asserts.true(env, refs[1].startswith("-reference:LibA=bazel-out/"), "Expected -reference:LibA=, got: %s" % refs)

    return analysistest.end(env)

reference_aliases_action_test = analysistest.make(_reference_aliases_action_test_impl)

def _env_location_collision_test_impl(ctx):
    env = analysistest.begin(ctx)

    environment = analysistest.target_under_test(env)[RunEnvironmentInfo].environment
    asserts.equals(env, "_main/tests/analysis/paths", environment["LOCAL"].removesuffix(".exe"))
    asserts.true(env, environment["SKYLIB"].endswith("/lib/paths.bzl"), "Expected the skylib file, got: %s" % environment["SKYLIB"])

    return analysistest.end(env)

env_location_collision_test = analysistest.make(_env_location_collision_test_impl)

def _keyfile_option_action_test_impl(ctx):
    env = analysistest.begin(ctx)

    # A generated key goes in as a File, so the flag carries its full output path.
    compile_actions = [a for a in analysistest.target_actions(env) if a.mnemonic == "CSharpCompile"]
    asserts.equals(env, 1, len(compile_actions))
    keys = [f for f in compile_actions[0].inputs.to_list() if f.basename == "generated_key.snk"]
    asserts.equals(env, 1, len(keys))
    asserts.false(env, keys[0].is_source)
    flag = "-keyfile:" + keys[0].path
    asserts.true(env, flag in compile_actions[0].argv, "Expected %s, got: %s" % (flag, compile_actions[0].argv))

    return analysistest.end(env)

keyfile_option_action_test = analysistest.make(_keyfile_option_action_test_impl)

def _default_outputs_test_impl(ctx):
    env = analysistest.begin(ctx)

    target = analysistest.target_under_test(env)
    name = target.label.name
    exe = target[DefaultInfo].files_to_run.executable.basename
    files = target[DefaultInfo].files.to_list()
    asserts.equals(
        env,
        sorted([exe, name + ".dll", name + ".pdb", name + ".runtimeconfig.json", name + ".deps.json", "dotnet"]),
        sorted([f.basename for f in files]),
        "Expected the app's files and one runtime directory, no per-file links",
    )
    asserts.equals(env, ["dotnet"], [f.basename for f in files if f.is_directory])

    # The directory also reaches a tool action through the runfiles
    runfiles = [f.short_path for f in target[DefaultInfo].default_runfiles.files.to_list()]
    asserts.true(env, [p for p in runfiles if p.endswith("/{}_/dotnet".format(name))], "Expected the runtime directory in the runfiles, got: %s" % runfiles)

    return analysistest.end(env)

default_outputs_test = analysistest.make(_default_outputs_test_impl)

def _interceptors_namespaces_action_test_impl(ctx):
    env = analysistest.begin(ctx)

    compile_actions = [a for a in analysistest.target_actions(env) if a.mnemonic == "CSharpCompile"]
    asserts.equals(env, 1, len(compile_actions))

    # csc keeps only the last InterceptorsNamespaces flag, so there must be one carrying every namespace.
    flags = [a for a in compile_actions[0].argv if a.lower().startswith("-features:interceptorsnamespaces=")]
    asserts.equals(env, ["-features:InterceptorsNamespaces=MyIx;Microsoft.Extensions.Validation.Generated"], flags)

    return analysistest.end(env)

interceptors_namespaces_action_test = analysistest.make(_interceptors_namespaces_action_test_impl)

def _off_by_default_generators_action_test_impl(ctx):
    env = analysistest.begin(ctx)

    compile_actions = [a for a in analysistest.target_actions(env) if a.mnemonic == "CSharpCompile"]
    asserts.equals(env, 1, len(compile_actions))
    action = compile_actions[0]
    analyzers = [a.rpartition("/")[2] for a in action.argv if a.startswith("-analyzer:")]
    inputs = [f.basename for f in action.inputs.to_list()]
    flags = [a for a in action.argv if a.lower().startswith("-features:interceptorsnamespaces=")]
    asserts.equals(env, 1, len(flags), "Expected one InterceptorsNamespaces flag, got: %s" % flags)
    namespaces = flags[0].partition("=")[2].split(";") if flags else []

    # Like dotnet build, a generator that is on runs only from a targeting pack the target references, and its
    # interceptors namespace comes with the property alone.
    for name, generator in QUIRKS.off_by_default_generators.generators.items():
        on = name in ctx.attr.on
        runs = on and ctx.attr.pack
        asserts.equals(env, runs, generator.dll in analyzers, "%s in -analyzer: %s" % (generator.dll, analyzers))
        asserts.equals(env, runs, generator.dll in inputs, "%s in compile inputs" % generator.dll)
        asserts.equals(env, on, generator.namespace in namespaces, "%s in: %s" % (generator.namespace, namespaces))

    return analysistest.end(env)

off_by_default_generators_action_test = analysistest.make(
    _off_by_default_generators_action_test_impl,
    attrs = {
        "on": attr.string_list(),
        "pack": attr.bool(mandatory = True),
    },
)

def _illink_analyzers_action_test_impl(ctx):
    env = analysistest.begin(ctx)

    actions = analysistest.target_actions(env)
    compile_actions = [a for a in actions if a.mnemonic == "CSharpCompile"]
    asserts.equals(env, 1, len(compile_actions))
    action = compile_actions[0]
    analyzers = [a.rpartition("/")[2] for a in action.argv if a.startswith("-analyzer:")]
    inputs = [f.basename for f in action.inputs.to_list()]
    properties = _written_content(actions, ".GeneratedMSBuildEditorConfig.editorconfig") or ""

    # dotnet build gets these from the Microsoft.NET.ILLink.Tasks pack for a trimmed app or once any analysis is on.
    on = bool(ctx.attr.properties)
    for dll in ["ILLink.RoslynAnalyzer.dll", "ILLink.CodeFixProvider.dll"]:
        asserts.equals(env, on, dll in analyzers, "%s in -analyzer: %s" % (dll, analyzers))
        asserts.equals(env, on, dll in inputs, "%s in compile inputs" % dll)

    # The pack's props make these visible to the analyzers, first in the build properties like dotnet build.
    if on:
        expected = "is_global = true\n" + "".join(["build_property.%s\n" % p for p in ctx.attr.properties]) + "build_property.TargetFramework = "
        asserts.true(env, properties.startswith(expected), "Expected the build properties to start with:\n%s\ngot:\n%s" % (expected, properties))
    else:
        asserts.false(env, "Analyzer = " in properties or "IncludeAllContentForSelfExtract" in properties, properties)

    return analysistest.end(env)

illink_analyzers_action_test = analysistest.make(
    _illink_analyzers_action_test_impl,
    attrs = {"properties": attr.string_list()},
)

def _code_style_analyzers_action_test_impl(ctx):
    env = analysistest.begin(ctx)

    actions = analysistest.target_actions(env)
    compile_actions = [a for a in actions if a.mnemonic == "CSharpCompile"]
    asserts.equals(env, 1, len(compile_actions))
    action = compile_actions[0]
    analyzers = [a for a in action.argv if a.startswith("-analyzer:")]
    inputs = [f.path for f in action.inputs.to_list()]
    properties = _written_content(actions, ".GeneratedMSBuildEditorConfig.editorconfig") or ""
    on = ctx.attr.analysis_level != ""

    for dll in [
        "Microsoft.CodeAnalysis.CodeStyle.dll",
        "Microsoft.CodeAnalysis.CodeStyle.Fixes.dll",
        "Microsoft.CodeAnalysis.CSharp.CodeStyle.dll",
        "Microsoft.CodeAnalysis.CSharp.CodeStyle.Fixes.dll",
    ]:
        found = [a.removeprefix("-analyzer:") for a in analyzers if a.endswith("/Sdks/Microsoft.NET.Sdk/codestyle/cs/" + dll)]
        asserts.equals(env, 1 if on else 0, len(found), "%s in -analyzer: %s" % (dll, analyzers))
        for f in found:
            asserts.true(env, f in inputs, "%s missing from compile inputs" % f)

    expected = ["build_property.EffectiveAnalysisLevelStyle = " + ctx.attr.analysis_level, "build_property.EnableCodeStyleSeverity = "] if on else []
    actual = [line for line in properties.split("\n") if "EffectiveAnalysisLevelStyle" in line or "EnableCodeStyleSeverity" in line]
    asserts.equals(env, expected, actual)
    return analysistest.end(env)

code_style_analyzers_action_test = analysistest.make(
    _code_style_analyzers_action_test_impl,
    attrs = {"analysis_level": attr.string()},
)

def _package_overrides_action_test_impl(ctx):
    env = analysistest.begin(ctx)

    compile_actions = [a for a in analysistest.target_actions(env) if a.mnemonic == "CSharpCompile"]
    asserts.equals(env, 1, len(compile_actions))

    # The package ships the same generator as the pack. Like dotnet build, the pack copy wins when its
    # PackageOverrides.txt lists the package at that version or newer, else the package copy does.
    copies = [a for a in compile_actions[0].argv if a.startswith(ctx.attr.option) and a.endswith("/" + ctx.attr.file)]
    asserts.equals(env, 1, len(copies), "Expected one %s, got: %s" % (ctx.attr.file, copies))
    asserts.equals(env, ctx.attr.pack_wins, len(copies) == 1 and ".App.Ref/" in copies[0], "Got: %s" % copies)

    return analysistest.end(env)

package_overrides_action_test = analysistest.make(
    _package_overrides_action_test_impl,
    attrs = {
        "file": attr.string(default = "Microsoft.Extensions.Logging.Generators.dll"),
        "option": attr.string(default = "-analyzer:"),
        "pack_wins": attr.bool(mandatory = True),
    },
)

def _sdk_ca_analyzers_action_test_impl(ctx):
    env = analysistest.begin(ctx)

    compile_actions = [a for a in analysistest.target_actions(env) if a.mnemonic == "CSharpCompile"]
    asserts.equals(env, 1, len(compile_actions))
    compile_action = compile_actions[0]
    inputs = [f.basename for f in compile_action.inputs.to_list()]

    # dotnet build passes these from the SDK's Sdks/Microsoft.NET.Sdk/analyzers folder.
    for dll in ["Microsoft.CodeAnalysis.NetAnalyzers.dll", "Microsoft.CodeAnalysis.CSharp.NetAnalyzers.dll"]:
        asserts.true(
            env,
            len([a for a in compile_action.argv if a.startswith("-analyzer:") and a.endswith("/" + dll)]) == 1,
            "Expected -analyzer:.../%s, got: %s" % (dll, compile_action.argv),
        )
        asserts.true(env, dll in inputs, "Expected %s in compile inputs" % dll)

    config = "analysislevel_11_default.globalconfig"
    asserts.true(
        env,
        len([a for a in compile_action.argv if a.startswith("-analyzerconfig:") and a.endswith("/" + config)]) == 1,
        "Expected -analyzerconfig:.../%s, got: %s" % (config, compile_action.argv),
    )
    asserts.true(env, config in inputs, "Expected %s in compile inputs" % config)

    # The build properties CA1416 reads, written per target like MSBuild's generated editorconfig.
    props = "lib_a.GeneratedMSBuildEditorConfig.editorconfig"
    asserts.true(env, props in inputs, "Expected %s in compile inputs" % props)
    asserts.true(
        env,
        len([a for a in compile_action.argv if a.startswith("-analyzerconfig:") and a.endswith("/" + props)]) == 1,
        "Expected -analyzerconfig:.../%s, got: %s" % (props, compile_action.argv),
    )

    return analysistest.end(env)

sdk_ca_analyzers_action_test = analysistest.make(_sdk_ca_analyzers_action_test_impl)

def _sdk_ca_analyzers_package_action_test_impl(ctx):
    env = analysistest.begin(ctx)

    compile_actions = [a for a in analysistest.target_actions(env) if a.mnemonic == "CSharpCompile"]
    asserts.equals(env, 1, len(compile_actions))
    compile_action = compile_actions[0]
    inputs = [f.path for f in compile_action.inputs.to_list()]

    # The package's analyzer replaces the SDK copy, as in dotnet build. Targeting pack generators still run.
    analyzer_args = [a for a in compile_action.argv if a.startswith("-analyzer:") and "NetAnalyzers" in a]
    asserts.equals(env, 2, len(analyzer_args), "Expected only the two package CA analyzers, got: %s" % analyzer_args)
    asserts.equals(env, [], [a for a in analyzer_args if "/net_analyzers_package/" not in a], "Expected no SDK copy, got: %s" % analyzer_args)

    # The package's targets pass its own AnalysisLevel config for the target framework in place of the SDK's, and
    # none when the package has no config for that level.
    config = ctx.attr.expected_config
    level_configs = [a for a in compile_action.argv if a.startswith("-analyzerconfig:") and "analysislevel_" in a]
    if config:
        asserts.equals(env, 1, len(level_configs), "Expected only the package analysislevel config, got: %s" % level_configs)
        asserts.true(env, level_configs and level_configs[0].endswith("/" + config), "Expected -analyzerconfig:.../%s, got: %s" % (config, level_configs))
        asserts.true(env, [p for p in inputs if p.endswith("/" + config)], "Expected %s in compile inputs" % config)
    else:
        asserts.equals(env, [], level_configs, "Expected no analysislevel config")
    asserts.false(
        env,
        [p for p in inputs if "/analyzers/" in p and ("NetAnalyzers" in p or "analysislevel_" in p)],
        "Expected no SDK analyzer files in compile inputs",
    )

    return analysistest.end(env)

sdk_ca_analyzers_package_action_test = analysistest.make(
    _sdk_ca_analyzers_package_action_test_impl,
    attrs = {"expected_config": attr.string()},
)

def _sdk_ca_analyzers_package_cs_only_action_test_impl(ctx):
    env = analysistest.begin(ctx)

    compile_actions = [a for a in analysistest.target_actions(env) if a.mnemonic == "CSharpCompile"]
    asserts.equals(env, 1, len(compile_actions))
    analyzer_args = [a for a in compile_actions[0].argv if a.startswith("-analyzer:") and "NetAnalyzers" in a]
    csharp_args = [a for a in analyzer_args if a.endswith("/Microsoft.CodeAnalysis.CSharp.NetAnalyzers.dll")]
    shared_args = [a for a in analyzer_args if a.endswith("/Microsoft.CodeAnalysis.NetAnalyzers.dll")]

    # Each dll comes from one place only, the package for the file it supplies and the SDK for the rest.
    asserts.equals(env, 1, len(csharp_args), "Expected one C# CA analyzer, got: %s" % analyzer_args)
    asserts.true(env, csharp_args and "/net_analyzers_cs_package/" in csharp_args[0], "Expected the package copy, got: %s" % csharp_args)
    asserts.equals(env, 1, len(shared_args), "Expected one shared CA analyzer, got: %s" % analyzer_args)
    asserts.true(env, shared_args and "/Sdks/Microsoft.NET.Sdk/analyzers/" in shared_args[0], "Expected the SDK copy, got: %s" % shared_args)

    return analysistest.end(env)

sdk_ca_analyzers_package_cs_only_action_test = analysistest.make(_sdk_ca_analyzers_package_cs_only_action_test_impl)

def _net_analyzers_real_package_action_test_impl(ctx):
    env = analysistest.begin(ctx)

    compile_actions = [a for a in analysistest.target_actions(env) if a.mnemonic == "CSharpCompile"]
    asserts.equals(env, 1, len(compile_actions))
    analyzer_args = [a for a in compile_actions[0].argv if a.startswith("-analyzer:") and "NetAnalyzers" in a]

    # The package has Microsoft.CodeAnalysis.NetAnalyzers.dll in analyzers/dotnet, the C# dll in analyzers/dotnet/cs
    # and the Visual Basic dll in analyzers/dotnet/vb. The cs folder also holds the Czech resources dll. Restore passes
    # the first two, and both replace the SDK copies.
    asserts.equals(
        env,
        [
            "analyzers/dotnet/Microsoft.CodeAnalysis.NetAnalyzers.dll",
            "analyzers/dotnet/cs/Microsoft.CodeAnalysis.CSharp.NetAnalyzers.dll",
        ],
        sorted(["analyzers/dotnet/" + a.partition("/analyzers/dotnet/")[2] for a in analyzer_args]),
        "Expected only the package's two CA analyzers, got: %s" % analyzer_args,
    )
    asserts.equals(env, [], [a for a in analyzer_args if "/Sdks/Microsoft.NET.Sdk/" in a], "Expected no SDK copy, got: %s" % analyzer_args)

    # The package ships no AnalysisLevel configs, so the SDK's stays on.
    level_configs = [a for a in compile_actions[0].argv if a.startswith("-analyzerconfig:") and "analysislevel_" in a]
    asserts.equals(env, 1, len(level_configs), "Expected one analysislevel config, got: %s" % level_configs)
    asserts.true(
        env,
        level_configs and "/Sdks/Microsoft.NET.Sdk/analyzers/" in level_configs[0] and level_configs[0].endswith("/analysislevel_10_default.globalconfig"),
        "Expected the SDK's analysislevel_10_default.globalconfig, got: %s" % level_configs,
    )

    return analysistest.end(env)

net_analyzers_real_package_action_test = analysistest.make(_net_analyzers_real_package_action_test_impl)

def _mstest_analyzer_config_action_test_impl(ctx):
    env = analysistest.begin(ctx)

    compile_actions = [a for a in analysistest.target_actions(env) if a.mnemonic == "CSharpCompile"]
    asserts.equals(env, 1, len(compile_actions))
    argv = compile_actions[0].argv
    inputs = [f.path for f in compile_actions[0].inputs.to_list()]

    # MSTest.Analyzers comes in through MSTest.TestFramework, and its targets add the config of the Default mode.
    config = "/globalconfigs/mstest-default.globalconfig"
    configs = [a for a in argv if a.startswith("-analyzerconfig:") and a.endswith(config)]
    asserts.equals(env, 1, len(configs), "Expected -analyzerconfig:...%s, got: %s" % (config, argv))
    asserts.true(env, [p for p in inputs if p.endswith(config)], "Expected %s in compile inputs" % config)

    # It is no AnalysisLevel config, so the SDK's stays on next to a NetAnalyzers package that ships none.
    level_configs = [a for a in argv if a.startswith("-analyzerconfig:") and "analysislevel_" in a]
    asserts.equals(env, 1, len(level_configs), "Expected one analysislevel config, got: %s" % level_configs)
    asserts.true(
        env,
        level_configs and level_configs[0].endswith("/analysislevel_10_default.globalconfig"),
        "Expected analysislevel_10_default.globalconfig, got: %s" % level_configs,
    )

    return analysistest.end(env)

mstest_analyzer_config_action_test = analysistest.make(_mstest_analyzer_config_action_test_impl)

def _package_analyzer_language_action_test_impl(ctx):
    env = analysistest.begin(ctx)

    compile_actions = [a for a in analysistest.target_actions(env) if a.mnemonic == "CSharpCompile"]
    asserts.equals(env, 1, len(compile_actions))

    # The package ships analyzers/cs and analyzers/vb, each with culture folders of resource dlls. Restore gives a C#
    # project only the analyzers/cs dlls.
    analyzers = sorted([
        a.partition("/analyzers/")[2]
        for a in compile_actions[0].argv
        if a.startswith("-analyzer:") and "microsoft.visualstudio.threading.analyzers" in a.lower()
    ])
    asserts.equals(
        env,
        [
            "cs/Microsoft.VisualStudio.Threading.Analyzers.CSharp.dll",
            "cs/Microsoft.VisualStudio.Threading.Analyzers.CodeFixes.dll",
            "cs/Microsoft.VisualStudio.Threading.Analyzers.dll",
        ],
        analyzers,
    )

    return analysistest.end(env)

package_analyzer_language_action_test = analysistest.make(_package_analyzer_language_action_test_impl)

def _transitive_package_analyzer_action_test_impl(ctx):
    env = analysistest.begin(ctx)

    compile_actions = [a for a in analysistest.target_actions(env) if a.mnemonic == "CSharpCompile"]
    asserts.equals(env, 1, len(compile_actions))

    # The generator comes from a package two hops away, like Microsoft.Extensions.Logging.Abstractions under
    # Microsoft.Extensions.Hosting.
    asserts.true(
        env,
        [a for a in compile_actions[0].argv if a.startswith("-analyzer:") and a.endswith("/Transitive.Generator.dll")],
        "missing the analyzer of a transitive package",
    )

    return analysistest.end(env)

transitive_package_analyzer_action_test = analysistest.make(_transitive_package_analyzer_action_test_impl)

def _coverage_includes_action_test_impl(ctx):
    env = analysistest.begin(ctx)

    # The bash runner or, on Windows, the PowerShell coverage script passes the filters to Coverlet.
    scripts = [
        a.content
        for a in analysistest.target_actions(env)
        if a.mnemonic == "FileWrite" and a.outputs.to_list()[0].basename.endswith(("_runner.sh", "_coverage.ps1"))
    ]
    script = "".join(scripts)
    for include in ["'[lib_a]*'", "'[coverage*lib]*'"]:
        asserts.true(env, include in script, "Expected Coverlet filter %s, got: %s" % (include, scripts))
    asserts.false(env, "[coverage-lib]" in script, "Coverlet drops a filter with '-', got: %s" % scripts)
    asserts.true(env, "coverlet/" + QUIRKS.coverlet.console_dll in script.replace("\\", "/"), "Expected the Coverlet console, got: %s" % scripts)

    return analysistest.end(env)

coverage_includes_action_test = analysistest.make(
    _coverage_includes_action_test_impl,
    config_settings = {
        "//command_line_option:collect_code_coverage": True,
        "//command_line_option:instrumentation_filter": "^//tests/analysis[/:]",
    },
)

def _one_copy_test_impl(ctx):
    env = analysistest.begin(ctx)

    # csc, the app dir and the runfiles tree must all use the same copy of a library built for two
    # frameworks, or the app compiles against one and loads the other.
    name = ctx.attr.assembly
    compile_actions = [a for a in analysistest.target_actions(env) if a.mnemonic == "CSharpCompile"]
    asserts.equals(env, 1, len(compile_actions))
    refs = [f.dirname for f in compile_actions[0].inputs.to_list() if f.basename == name + ".ref.dll"]
    asserts.equals(env, 1, len(refs), "Expected one %s reference passed to csc, got: %s" % (name, refs))

    app_dlls = [
        a.inputs.to_list()[0].dirname
        for a in analysistest.target_actions(env)
        if a.mnemonic == "Symlink" and [o for o in a.outputs.to_list() if o.basename == name + ".dll" and o.dirname.endswith("_")]
    ]
    app_pdbs = [
        a.inputs.to_list()[0].dirname
        for a in analysistest.target_actions(env)
        if a.mnemonic == "Symlink" and [o for o in a.outputs.to_list() if o.basename == name + ".pdb" and o.dirname.endswith("_")]
    ]
    target = analysistest.target_under_test(env)
    path = target.label.package + "/" + name + ".dll"
    runfiles = target[DefaultInfo].default_runfiles
    linked = [s.target_file.dirname for s in runfiles.root_symlinks.to_list() if s.path == "_main/" + path]
    runfiles_dlls = linked or [f.dirname for f in runfiles.files.to_list() if f.short_path == path]
    asserts.equals(env, refs[:1], app_dlls, "Expected app dir %s.dll from the compiled reference's directory" % name)
    asserts.equals(env, refs[:1], app_pdbs, "Expected app dir %s.pdb from the compiled reference's directory" % name)
    asserts.equals(env, refs[:1], runfiles_dlls, "Expected runfiles %s from the compiled reference's directory" % path)

    if ctx.attr.content:
        # A generated content file is a different File in each configuration.
        app_content = [
            a.inputs.to_list()[0].dirname.split("/bin/")[0]
            for a in analysistest.target_actions(env)
            if a.mnemonic == "Symlink" and [o for o in a.outputs.to_list() if o.basename == ctx.attr.content and o.dirname.endswith("_")]
        ]
        asserts.equals(env, [r.split("/bin/")[0] for r in refs[:1]], app_content, "Expected one app dir %s from the compiled reference's configuration" % ctx.attr.content)

    return analysistest.end(env)

one_copy_test = analysistest.make(
    _one_copy_test_impl,
    attrs = {
        "assembly": attr.string(mandatory = True),
        "content": attr.string(doc = "A generated content file of the assembly that must land once."),
    },
)

def _content_once_test_impl(ctx):
    env = analysistest.begin(ctx)
    name = ctx.attr.content
    app_content = [
        o.short_path
        for a in analysistest.target_actions(env)
        if a.mnemonic == "Symlink"
        for o in a.outputs.to_list()
        if o.basename == name and o.dirname.endswith("_")
    ]
    asserts.equals(env, 1, len(app_content), "Expected one app dir %s, got: %s" % (name, app_content))
    target = analysistest.target_under_test(env)
    path = "_main/" + target.label.package + "/" + name
    linked = [s.path for s in target[DefaultInfo].default_runfiles.root_symlinks.to_list() if s.path == path]
    asserts.equals(env, [path], linked, "Expected one runfiles %s" % path)
    return analysistest.end(env)

# A content file lands once in the app dir and in runfiles.
content_once_test = analysistest.make(
    _content_once_test_impl,
    attrs = {"content": attr.string(mandatory = True)},
)

def _runfiles_no_shadow_test_impl(ctx):
    env = analysistest.begin(ctx)

    # Bazel 7 reports two artifacts at one runfiles path as an ERROR, whether a symlink lands on an
    # artifact's own path or one target built in two configurations puts both copies there.
    runfiles = analysistest.target_under_test(env)[DefaultInfo].default_runfiles
    files = {}
    for f in runfiles.files.to_list():
        files.setdefault(f.short_path, []).append(f)
    clashes = ["%s: %s" % (p, [f.path for f in fs]) for p, fs in files.items() if len(fs) > 1]
    asserts.equals(env, [], clashes, "Expected one file per runfiles path")
    shadowed = [
        "%s -> %s" % (s.path, s.target_file.path)
        for s in runfiles.root_symlinks.to_list()
        if s.path.removeprefix("_main/") in files and files[s.path.removeprefix("_main/")][0] != s.target_file
    ]
    asserts.equals(env, [], shadowed, "Expected no runfiles root symlink over another file at the same path")

    return analysistest.end(env)

runfiles_no_shadow_test = analysistest.make(_runfiles_no_shadow_test_impl)

def _runtime_outside_package_test_impl(ctx):
    env = analysistest.begin(ctx)

    # The executable sits at <package>/<name>, so runtime files there collide with a target named
    # dotnet, host or shared. They belong in <name>_/dotnet.
    target = analysistest.target_under_test(env)
    pkg = "_main/" + target.label.package + "/"
    runfiles = target[DefaultInfo].default_runfiles
    at_package = [
        s.path
        for s in runfiles.root_symlinks.to_list()
        if s.path.startswith(pkg + "shared/") or s.path.startswith(pkg + "host/") or s.path in [pkg + "dotnet", pkg + "dotnet.exe"] or "hostfxr" in s.path
    ]
    asserts.equals(env, [], at_package, "Expected no runtime file in the package's runfiles")

    return analysistest.end(env)

runtime_outside_package_test = analysistest.make(_runtime_outside_package_test_impl)

def _dependency_pdb_test_impl(ctx):
    env = analysistest.begin(ctx)
    target = analysistest.target_under_test(env)
    app_dir = target.label.name + "_/"
    outputs = [f.short_path for f in target[DefaultInfo].files.to_list()]
    symlinks = [s.path for s in target[DefaultInfo].default_runfiles.root_symlinks.to_list()]
    for name in ["lib_a.pdb", "lib_b.pdb"]:
        asserts.true(env, "tests/analysis/" + app_dir + name in outputs, "Expected %s in the app dir, got: %s" % (name, outputs))
        asserts.true(env, "_main/tests/analysis/" + name in symlinks, "Expected %s in runfiles, got: %s" % (name, symlinks))
    return analysistest.end(env)

# Each dependency's pdb sits next to its dll, so its stack trace frames get file and line.
dependency_pdb_test = analysistest.make(_dependency_pdb_test_impl)

def _public_compile_impl(ctx):
    return csharp_common.compile(ctx, srcs = ctx.files.srcs, deps = ctx.attr.deps)

# A rule outside this module that compiles through the public entry.
public_compile = rule(
    implementation = _public_compile_impl,
    attrs = dict(
        csharp_common.attrs,
        deps = attr.label_list(providers = [CSharpInfo]),
        srcs = attr.label_list(allow_files = [".cs"]),
    ),
    toolchains = csharp_common.toolchains,
)

def _public_compile_test_impl(ctx):
    env = analysistest.begin(ctx)
    target = analysistest.target_under_test(env)
    info = target[CSharpInfo]
    asserts.true(env, info.target_framework != "", "the toolchain framework fills in")
    asserts.equals(env, "public_compiled.dll", info.runtime_dll.basename)
    compiles = [a for a in analysistest.target_actions(env) if a.mnemonic == "CSharpCompile"]
    asserts.equals(env, 1, len(compiles))
    inputs = [f.basename for f in compiles[0].inputs.to_list()]
    asserts.true(env, "LibB.cs" in inputs, "srcs reach csc")
    asserts.true(env, "lib_a.ref.dll" in inputs or "lib_a.dll" in inputs, "deps reach csc: %s" % inputs)
    return analysistest.end(env)

public_compile_test = analysistest.make(_public_compile_test_impl)

def _base64_test_impl(ctx):
    env = unittest.begin(ctx)

    # Razor's TargetPath values from dotnet build, then the UTF-8 bytes of a non-ASCII path and each padding length.
    asserts.equals(env, "SGVsbG8ucmF6b3I=", base64("Hello.razor"))
    asserts.equals(env, "UGFnZXMvSW5kZXguY3NodG1s", base64("Pages/Index.cshtml"))
    asserts.equals(env, "R3LDvMOfZS5yYXpvcg==", base64("Grüße.razor"))
    asserts.equals(env, "5pel5pys6KqeLnJhem9y", base64("日本語.razor"))
    asserts.equals(env, "", base64(""))
    asserts.equals(env, "YQ==", base64("a"))
    asserts.equals(env, "YWI=", base64("ab"))
    asserts.equals(env, "fg==", base64("~"))

    return unittest.end(env)

base64_test = unittest.make(_base64_test_impl)

def _web_analyzers_action_test_impl(ctx):
    env = analysistest.begin(ctx)

    compile_actions = [a for a in analysistest.target_actions(env) if a.mnemonic == "CSharpCompile"]
    asserts.equals(env, 1, len(compile_actions))
    argv = compile_actions[0].argv
    inputs = [f.path for f in compile_actions[0].inputs.to_list()]
    web = [a.removeprefix("-analyzer:") for a in argv if a.startswith("-analyzer:") and "/Microsoft.NET.Sdk.Web/analyzers/cs/" in a]
    names = sorted([a.rpartition("/")[2] for a in web])
    expected = ["Microsoft.AspNetCore.Analyzers.dll", "Microsoft.AspNetCore.Mvc.Analyzers.dll"] if ctx.attr.web else []
    asserts.equals(env, expected, names)
    for dll in web:
        asserts.true(env, dll in inputs, "Expected %s in compile inputs" % dll)

    return analysistest.end(env)

web_analyzers_action_test = analysistest.make(
    _web_analyzers_action_test_impl,
    attrs = {"web": attr.bool()},
)

def _razor_action_test_impl(ctx):
    env = analysistest.begin(ctx)

    compile_actions = [a for a in analysistest.target_actions(env) if a.mnemonic == "CSharpCompile"]
    asserts.equals(env, 1, len(compile_actions))
    argv = compile_actions[0].argv
    inputs = [f.path for f in compile_actions[0].inputs.to_list()]
    razor_inputs = [p for p in inputs if "Microsoft.NET.Sdk.Razor" in p]
    if not ctx.attr.razor:
        asserts.equals(env, [], razor_inputs)
        asserts.false(env, any(["Microsoft.NET.Sdk.Razor" in a or a.startswith("--razor-") for a in argv]), "Expected no Razor generator, got: %s" % argv)
        return analysistest.end(env)

    asserts.true(env, any([a.startswith("-analyzer:") and a.endswith("/Microsoft.CodeAnalysis.Razor.Compiler.dll") for a in argv]), "Expected the Razor generator, got: %s" % argv)

    # A sandbox or remote executor sees only the declared inputs, so each generator dll must be one.
    generator = [a.removeprefix("-analyzer:") for a in argv if a.startswith("-analyzer:") and "/Microsoft.NET.Sdk.Razor/source-generators/" in a]
    asserts.true(env, len(generator) >= 1, "Expected Razor generator dlls, got: %s" % argv)
    for dll in generator:
        asserts.true(env, dll in inputs, "Expected the generator %s in inputs, got: %s" % (dll, inputs))
    asserts.true(env, any([a.endswith("razor_lib.RazorAssemblyInfo.cs") for a in argv]), "Expected RazorAssemblyInfo.cs, got: %s" % argv)
    asserts.false(env, "-features:use-roslyn-tokenizer=true" in argv, "net8.0 takes no Roslyn tokenizer: %s" % argv)
    for path in ["Hello.razor", "Pages/Index.cshtml"]:
        asserts.true(env, "tests/analysis/" + path in inputs, "Expected %s in inputs, got: %s" % (path, inputs))
        asserts.true(env, "-additionalfile:tests/analysis/" + path in argv, "Expected -additionalfile for %s, got: %s" % (path, argv))

    # The worker adds each TargetPath to the build properties, like dotnet build's GeneratedMSBuildEditorConfig.
    asserts.true(env, any([a.startswith("--razor-config=") and a.endswith("/razor_lib.GeneratedMSBuildEditorConfig.editorconfig") for a in argv]), argv)
    asserts.false(env, any([a.startswith("-analyzerconfig:") and a.endswith(".GeneratedMSBuildEditorConfig.editorconfig") for a in argv]), argv)
    index = argv.index("-additionalfile:tests/analysis/Pages/Index.cshtml")
    asserts.equals(env, "--razor-target-path=UGFnZXMvSW5kZXguY3NodG1s", argv[index + 1])
    asserts.false(env, any([a.endswith(".razor") or a.endswith(".cshtml") for a in argv if not a.startswith("-")]), "Expected no Razor file as a C# source, got: %s" % argv)

    properties = _written_content(analysistest.target_actions(env), ".GeneratedMSBuildEditorConfig.editorconfig")
    asserts.true(env, "build_property.RootNamespace = razor_lib\n" in properties, properties)
    asserts.true(env, "build_property.RazorLangVersion = 8.0\n" in properties, properties)
    info = _written_content(analysistest.target_actions(env), "razor_lib.RazorAssemblyInfo.cs")
    asserts.true(env, '[assembly: global::Microsoft.AspNetCore.Mvc.ApplicationParts.ProvideApplicationPartFactoryAttribute("Microsoft.AspNetCore.Mvc.ApplicationParts.ConsolidatedAssemblyApplicationPartFactory, Microsoft.AspNetCore.Mvc.Razor")]' in info, info)

    return analysistest.end(env)

razor_action_test = analysistest.make(_razor_action_test_impl, attrs = {"razor": attr.bool()})

def _razor_generator_only_action_test_impl(ctx):
    env = analysistest.begin(ctx)

    compile_actions = [a for a in analysistest.target_actions(env) if a.mnemonic == "CSharpCompile"]
    asserts.equals(env, 1, len(compile_actions))
    argv = compile_actions[0].argv
    inputs = [f.path for f in compile_actions[0].inputs.to_list()]
    generator = [a.removeprefix("-analyzer:") for a in argv if a.startswith("-analyzer:") and "/Microsoft.NET.Sdk.Razor/source-generators/" in a]
    names = [dll.rpartition("/")[2] for dll in generator]
    asserts.true(env, "Microsoft.CodeAnalysis.Razor.Compiler.dll" in names, "Expected the Razor generator, got: %s" % argv)
    for dll in generator:
        asserts.true(env, dll in inputs, "Expected the generator %s in inputs" % dll)
    asserts.true(env, "-features:use-roslyn-tokenizer=true" in argv, "Expected the Roslyn tokenizer, got: %s" % argv)
    asserts.false(env, any([a.startswith("--razor-") or a.endswith(".RazorAssemblyInfo.cs") for a in argv]), "Expected no Razor files or config, got: %s" % argv)
    properties = _written_content(analysistest.target_actions(env), ".GeneratedMSBuildEditorConfig.editorconfig")
    asserts.true(env, "build_property.RootNamespace = web_lib\n" in properties, properties)

    return analysistest.end(env)

razor_generator_only_action_test = analysistest.make(_razor_generator_only_action_test_impl)

def _razor_config_test_impl(ctx):
    env = analysistest.begin(ctx)

    actions = analysistest.target_actions(env)
    compile_actions = [a for a in actions if a.mnemonic == "CSharpCompile"]
    asserts.equals(env, 1, len(compile_actions))
    argv = compile_actions[0].argv
    for path, target_path in ctx.attr.target_paths.items():
        index = [i for i, a in enumerate(argv) if a.startswith("-additionalfile:") and a.endswith(path)]
        asserts.equals(env, 1, len(index), "Expected one -additionalfile for %s, got: %s" % (path, argv))
        if index:
            asserts.equals(env, "--razor-target-path=" + target_path, argv[index[0] + 1])
    asserts.equals(env, ctx.attr.roslyn_tokenizer, "-features:use-roslyn-tokenizer=true" in argv)
    asserts.equals(env, ctx.attr.razor_assembly_info, any([a.endswith(".RazorAssemblyInfo.cs") for a in argv]))

    return analysistest.end(env)

razor_config_test = analysistest.make(_razor_config_test_impl, attrs = {
    "razor_assembly_info": attr.bool(),
    "roslyn_tokenizer": attr.bool(),
    "target_paths": attr.string_dict(),
})

def _razor_app_parts_test_impl(ctx):
    env = analysistest.begin(ctx)

    actions = analysistest.target_actions(env)
    compile_actions = [a for a in actions if a.mnemonic == "CSharpCompile"]
    asserts.equals(env, 1, len(compile_actions))
    argv = compile_actions[0].argv
    name = ctx.attr.target_under_test.label.name + ".MvcApplicationPartsAssemblyInfo.cs"
    discovery = [a for a in actions if a.mnemonic == "CSharpApplicationParts"]
    asserts.equals(env, 1 if ctx.attr.assemblies else 0, len(discovery))
    asserts.equals(env, bool(ctx.attr.assemblies), any([a.endswith("/" + name) for a in argv]), "Expected %s in the compile only when dependencies are inspected, got: %s" % (name, argv))
    if ctx.attr.assemblies and discovery:
        action = discovery[0]
        output = action.outputs.to_list()[0]
        asserts.equals(env, name, output.basename)
        asserts.true(env, output.path in argv, "Expected %s in compiler arguments: %s" % (output.path, argv))
        asserts.true(env, output.path in [f.path for f in compile_actions[0].inputs.to_list()], "Expected the compiler to read %s" % output.path)
        asserts.true(env, "--optional-source=" + output.path in argv, "Expected the worker to omit %s when no parts are found" % output.path)
        inputs = [f.path for f in action.inputs.to_list()]
        for assembly in ctx.attr.assemblies:
            mapped = [a for a in action.argv if a.startswith("implementation=") and a.endswith("/" + assembly + ".dll")]
            direct = [a for a in action.argv if a.startswith("assembly=") and a.endswith("/" + assembly + ".dll")]
            if assembly == "Microsoft.AspNetCore.OpenApi":
                asserts.true(env, bool(direct), "Expected the package assembly %s in application part discovery" % assembly)
            else:
                asserts.true(env, bool(mapped), "Expected the implementation assembly %s in application part discovery, got: %s" % (assembly, action.argv))
            for m in mapped:
                compile_ref, _, implementation = m.removeprefix("implementation=").partition("\t")
                asserts.true(env, "assembly=" + compile_ref in action.argv, "Expected discovery of %s" % compile_ref)
                asserts.true(env, implementation in inputs, "Expected %s among discovery inputs" % implementation)
            for d in direct:
                asserts.true(env, d.removeprefix("assembly=") in inputs, "Expected %s among discovery inputs" % d)
        asserts.equals(
            env,
            [
                "mvc=Microsoft.AspNetCore.Mvc",
                "mvc=Microsoft.AspNetCore.Mvc.Abstractions",
                "mvc=Microsoft.AspNetCore.Mvc.ApiExplorer",
                "mvc=Microsoft.AspNetCore.Mvc.Core",
                "mvc=Microsoft.AspNetCore.Mvc.Cors",
                "mvc=Microsoft.AspNetCore.Mvc.DataAnnotations",
                "mvc=Microsoft.AspNetCore.Mvc.Formatters.Json",
                "mvc=Microsoft.AspNetCore.Mvc.Formatters.Xml",
                "mvc=Microsoft.AspNetCore.Mvc.Localization",
                "mvc=Microsoft.AspNetCore.Mvc.NewtonsoftJson",
                "mvc=Microsoft.AspNetCore.Mvc.Razor",
                "mvc=Microsoft.AspNetCore.Mvc.RazorPages",
                "mvc=Microsoft.AspNetCore.Mvc.TagHelpers",
                "mvc=Microsoft.AspNetCore.Mvc.ViewFeatures",
            ],
            [a for a in action.argv if a.startswith("mvc=")],
        )

    return analysistest.end(env)

razor_app_parts_test = analysistest.make(_razor_app_parts_test_impl, attrs = {"assemblies": attr.string_list()})

mvc_application_parts_action_test = razor_app_parts_test

def _razor_embedded_validation_test_impl(ctx):
    env = analysistest.begin(ctx)

    actions = analysistest.target_actions(env)
    compile_actions = [a for a in actions if a.mnemonic == "CSharpCompile"]
    asserts.equals(env, 1, len(compile_actions))
    argv = compile_actions[0].argv
    inputs = [f.path for f in compile_actions[0].inputs.to_list()]
    expected = {
        "EmbeddedAttribute.cs": """// <auto-generated/>
namespace Microsoft.CodeAnalysis
{
internal sealed partial class EmbeddedAttribute : global::System.Attribute
{
}
}
""",
        "ValidatableTypeAttribute.cs": """// <auto-generated/>
namespace Microsoft.Extensions.Validation.Embedded
{
[global::Microsoft.CodeAnalysis.EmbeddedAttribute]
[global::System.AttributeUsage(global::System.AttributeTargets.Class)]
internal sealed class ValidatableTypeAttribute : global::System.Attribute
{
}
}
""",
    }
    written = {}
    for a in actions:
        if a.mnemonic == "FileWrite":
            for f in a.outputs.to_list():
                if f.basename in expected:
                    written[f.basename] = a.content
    asserts.equals(env, expected if ctx.attr.embedded else {}, written)
    for name in expected:
        compiled = [p for p in inputs if p.endswith("/" + name)]
        asserts.equals(env, 1 if ctx.attr.embedded else 0, len(compiled), "Expected compile input %s: %s, got: %s" % (name, ctx.attr.embedded, inputs))
        for p in compiled:
            asserts.equals(env, 1, len([a for a in argv if a == p]), "Expected %s once in compile arguments, got: %s" % (p, argv))
    usings = _written_content(actions, ".GlobalUsings.g.cs") or ""
    asserts.equals(env, 1 if ctx.attr.embedded else 0, usings.count("global using global::Microsoft.Extensions.Validation.Embedded;\n"), usings)

    return analysistest.end(env)

razor_embedded_validation_test = analysistest.make(_razor_embedded_validation_test_impl, attrs = {"embedded": attr.bool()})

def _razor_sdk_action_test_impl(ctx):
    env = analysistest.begin(ctx)

    target = analysistest.target_under_test(env)
    asserts.equals(env, [], target[CSharpInfo].framework_references.to_list())
    compile_actions = [a for a in analysistest.target_actions(env) if a.mnemonic == "CSharpCompile"]
    asserts.equals(env, 1, len(compile_actions))
    argv = compile_actions[0].argv
    inputs = [f.path for f in compile_actions[0].inputs.to_list()]
    asserts.true(env, any([a.startswith("-analyzer:") and a.endswith("/Microsoft.CodeAnalysis.Razor.Compiler.dll") for a in argv]), "Expected the Razor generator, got: %s" % argv)
    asserts.equals(env, [], [p for p in inputs if "Microsoft.AspNetCore.App.Ref" in p])
    usings = _written_content(analysistest.target_actions(env), ".GlobalUsings.g.cs")

    # The Razor SDK adds only the embedded validation using beyond the base implicit usings.
    base_usings = usings.replace("global using global::Microsoft.Extensions.Validation.Embedded;\n", "")
    asserts.false(env, "Microsoft.AspNetCore" in base_usings or "Microsoft.Extensions" in base_usings, "Expected only the base implicit usings for the Razor SDK, got: %s" % usings)

    return analysistest.end(env)

razor_sdk_action_test = analysistest.make(_razor_sdk_action_test_impl)

def _razor_binary_content_root_test_impl(ctx):
    env = analysistest.begin(ctx)

    environment = analysistest.target_under_test(env)[RunEnvironmentInfo].environment
    asserts.false(env, "DOTNET_CONTENTROOT" in environment, "Expected no DOTNET_CONTENTROOT for a Razor class library binary, got: %s" % environment)

    return analysistest.end(env)

razor_binary_content_root_test = analysistest.make(_razor_binary_content_root_test_impl)

def _sdk_quirks_action_test_impl(ctx):
    env = analysistest.begin(ctx)

    # The target follows its SDK's row in the quirks table and none of what the other SDKs add.
    row = QUIRKS.sdks[ctx.attr.sdk]
    target = analysistest.target_under_test(env)
    actions = analysistest.target_actions(env)
    frameworks = target[CSharpInfo].framework_references.to_list()
    for name in row.framework_references:
        asserts.true(env, name in frameworks, "Expected %s in %s" % (name, frameworks))

    usings = _written_content(actions, ".GlobalUsings.g.cs")
    by_version = [ns for added in QUIRKS.implicit_usings.since.values() for ns in added]
    for other in QUIRKS.sdks.values():
        for ns in other.implicit_usings:
            if ns not in by_version:
                asserts.equals(env, ns in row.implicit_usings, "global using global::%s;\n" % ns in usings, "%s in: %s" % (ns, usings))

    runtimeconfig = _written_content(actions, ".runtimeconfig.json")
    for other in QUIRKS.sdks.values():
        for key in other.runtime_config:
            entry = '"%s": %s' % (key, json.encode(row.runtime_config[key])) if key in row.runtime_config else '"%s":' % key
            asserts.equals(env, key in row.runtime_config, entry in runtimeconfig, "%s in: %s" % (entry, runtimeconfig))

    compile_actions = [a for a in actions if a.mnemonic == "CSharpCompile"]
    asserts.equals(env, 1, len(compile_actions))
    web = [a for a in compile_actions[0].argv if a.startswith("-analyzer:") and "/Microsoft.NET.Sdk.Web/analyzers/" in a]
    asserts.equals(env, row.web_analyzers, bool(web), "Web SDK analyzers: %s" % web)
    razor = [a for a in compile_actions[0].argv if a.startswith("-analyzer:") and "/Microsoft.NET.Sdk.Razor/source-generators/" in a]
    asserts.equals(env, row.razor, bool(razor), "Razor generator: %s" % razor)

    environment = target[RunEnvironmentInfo].environment
    asserts.equals(env, row.content_root, "DOTNET_CONTENTROOT" in environment, "DOTNET_CONTENTROOT in: %s" % environment)

    return analysistest.end(env)

sdk_quirks_action_test = analysistest.make(
    _sdk_quirks_action_test_impl,
    attrs = {"sdk": attr.string(mandatory = True)},
)

def _xunit3_entry_point_action_test_impl(ctx):
    env = analysistest.begin(ctx)

    # A library test on xunit.v3 compiles as a program with the Main that xunit.v3.core's targets write.
    compile_actions = [a for a in analysistest.target_actions(env) if a.mnemonic == "CSharpCompile"]
    asserts.equals(env, 1, len(compile_actions))
    argv = compile_actions[0].argv
    name = ctx.attr.target_under_test.label.name + "_XunitAutoGeneratedEntryPoint.cs"
    asserts.equals(env, ctx.attr.xunit_v3, any([a.endswith("/" + name) for a in argv]), "Expected %s only on xunit.v3, got: %s" % (name, argv))
    if ctx.attr.xunit_v3:
        asserts.true(env, "-target:exe" in argv, "Expected -target:exe on xunit.v3, got: %s" % argv)
        asserts.false(env, any([a.endswith("/Microsoft.NET.Test.Sdk.Program.cs") for a in argv]), "Expected no Microsoft.NET.Test.Sdk.Program.cs on xunit.v3, got: %s" % argv)

    return analysistest.end(env)

xunit3_entry_point_action_test = analysistest.make(
    _xunit3_entry_point_action_test_impl,
    attrs = {"xunit_v3": attr.bool()},
)

def _test_sdk_program_action_test_impl(ctx):
    env = analysistest.begin(ctx)

    # Microsoft.NET.Test.Sdk's targets make a library test a program with an empty Main, like dotnet build.
    compile_actions = [a for a in analysistest.target_actions(env) if a.mnemonic == "CSharpCompile"]
    asserts.equals(env, 1, len(compile_actions))
    argv = compile_actions[0].argv

    # generate_program_file = False leaves it a library, like GenerateProgramFile=false.
    program = ctx.attr.generate_program_file
    asserts.equals(env, program, any([a.endswith("/Microsoft.NET.Test.Sdk.Program.cs") for a in argv]), "Expected Microsoft.NET.Test.Sdk.Program.cs only with generate_program_file, got: %s" % argv)
    asserts.equals(env, program, "-target:exe" in argv, "Expected -target:exe only with generate_program_file, got: %s" % argv)
    asserts.equals(env, not program, "-target:library" in argv, "Expected -target:library only without generate_program_file, got: %s" % argv)

    return analysistest.end(env)

test_sdk_program_action_test = analysistest.make(
    _test_sdk_program_action_test_impl,
    attrs = {"generate_program_file": attr.bool(default = True)},
)
