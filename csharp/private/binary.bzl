"""Binary and test rules for rules_csharp."""

load(":common.bzl", "CSHARP_TOOLCHAIN", "TARGET_FRAMEWORKS", "TARGET_FRAMEWORK_DOC", "TARGET_FRAMEWORK_FLAG_ATTR", "assembly_copies", "csharp_toolchain", "target_framework_transition")
load(":compile.bzl", "ADDITIONAL_COMPILER_OPTIONS_DOC", "ADDITIONAL_FILES_DOC", "ALLOW_UNSAFE_BLOCKS_DOC", "COPY_TO_OUTPUT_DOC", "DATA_DOC", "DEFINES_DOC", "EDITORCONFIG_FILES_DOC", "FRAMEWORK_REFERENCES_DOC", "GENERATE_ASSEMBLY_INFO_DOC", "GENERATE_DOCUMENTATION_FILE_DOC", "INTERNALS_VISIBLE_TO_DOC", "LANGVERSION_DOC", "NATIVE_LIBS_DOC", "OUTPUT_ASSEMBLY_DOC", "RESOURCES_DOC", "SDK_DOC", "USINGS_DOC", "WARNING_LEVEL_DOC", "compile_assembly", "library_runfiles", "output_assembly", "own_content")
load(":providers.bzl", "CSharpAnalyzerInfo", "CSharpInfo", "CSharpToolchainInfo")
load(":toolchain_impl.bzl", "SEALED_DOTNET_ENV")

def _rlocation_path(ctx, f):
    # A file from another repository has a short path of ../<repo>/<path>.
    if f.short_path.startswith("../"):
        return f.short_path[3:]
    return ctx.workspace_name + "/" + f.short_path

def _runtime_layout(files, frameworks):
    """Maps each hostfxr file and each file of the given shared frameworks to its path in a .NET root."""
    prefixes = ["host/fxr/"] + ["shared/%s/" % name for name in frameworks]
    layout = {}
    for f in files:
        # short_path of a file in a repository is ../<repo>/<path in the repo>
        rel = f.short_path.split("/", 2)[2] if f.short_path.startswith("../") else f.short_path
        if [p for p in prefixes if rel.startswith(p)]:
            layout[rel] = f
    return layout

def _binary_common_impl(ctx, is_test = False):
    toolchain = csharp_toolchain(ctx)

    # The dotnet the app runs on is the target platform's. dotnet_muxer runs build actions on the exec platform.
    target_muxer = toolchain.runtime_muxer or toolchain.dotnet_muxer

    # The app and everything it loads sit together in their own directory, so the host finds them
    # with or without a runfiles tree (Windows has none by default). The host resolves symlinks on
    # the app dll, so the dll is compiled there rather than linked in.
    app_dir = ctx.label.name + "_/"

    # Compile the assembly
    compile_providers = compile_assembly(ctx, ctx.files.srcs, ctx.attr.deps, ctx.attr.exports, ctx.attr.target_framework, out_dir = app_dir)
    csharp_info = compile_providers[0]
    main_dll = csharp_info.runtime_dll
    pdb = csharp_info.pdb
    assembly = output_assembly(ctx)

    # The same copy of a library built for two frameworks that the compile referenced.
    dropped = assembly_copies(csharp_info.transitive_assemblies, csharp_info.target_framework).dropped
    transitive_runtime_dlls = [f for f in csharp_info.transitive_runtime_dlls.to_list() if f not in dropped]

    # The host loads one assembly per name, so a second one with the same name would silently go missing.
    # One target built for two frameworks is still one assembly. Prebuilt packages often ship the same
    # dll, like Microsoft.TestPlatform.CoreUtilities in both test platform packages. The app keeps the
    # first of those in dependency order where MSBuild would pick the higher version, so only a clash
    # with an assembly built here fails.
    assembly_owners = {}
    for f in transitive_runtime_dlls:
        other = assembly_owners.setdefault(f.basename.lower(), f)
        if other.owner != f.owner and not (other.is_source and f.is_source):
            built = other if f.is_source else f
            fail("""{} loads two assemblies named {}, from {} and {}. Set output_assembly on {} so each \
name is unique.""".format(ctx.label, f.basename.removesuffix(".dll"), other.owner, f.owner, built.owner))

    #monikers
    tfm = csharp_info.target_framework or "net8.0"
    version_num = tfm.replace("net", "")
    major = version_num.split(".")[0]
    framework_version = major + ".0.0"

    pkg = ctx.label.package
    probing_paths = ['"."']
    if pkg:
        probing_paths.append('"{}"'.format(pkg))
    probing_paths_str = ", ".join(probing_paths)

    # 1. Synthesize <name>.runtimeconfig.json
    runtimeconfig_json = ctx.actions.declare_file(app_dir + assembly + ".runtimeconfig.json")
    frameworks = csharp_info.framework_references.to_list()
    if frameworks:
        framework_section = """    "frameworks": [
%s
    ],""" % ",\n".join([
            """      {
        "name": "%s",
        "version": "%s"
      }""" % (name, framework_version)
            for name in ["Microsoft.NETCore.App"] + sorted(frameworks)
        ])
    else:
        framework_section = """    "framework": {
      "name": "Microsoft.NETCore.App",
      "version": "%s"
    },""" % framework_version

    runtimeconfig_content = """{{
  "runtimeOptions": {{
    "tfm": "{tfm}",
{framework_section}
    "additionalProbingPaths": [
      {probing_paths_str}
    ],
    "configProperties": {{
{gc_server}      "System.Reflection.NullabilityInfoContext.IsSupported": true
    }}
  }}
}}
""".format(
        tfm = tfm,
        framework_section = framework_section,
        # Like dotnet build, only the Web SDK turns on server GC.
        gc_server = '      "System.GC.Server": true,\n' if getattr(ctx.attr, "sdk", "") == "Microsoft.NET.Sdk.Web" else "",
        probing_paths_str = probing_paths_str,
    )
    ctx.actions.write(
        output = runtimeconfig_json,
        content = runtimeconfig_content,
    )

    # 2. Synthesize <name>.deps.json
    deps_json = ctx.actions.declare_file(app_dir + assembly + ".deps.json")

    main_deps = {}
    target_entries = []
    library_entries = []

    seen_dep_names = {assembly: True}
    for dep_file in transitive_runtime_dlls:
        if dep_file.basename != main_dll.basename:
            dep_name = dep_file.basename[:-4] if dep_file.basename.endswith(".dll") else dep_file.basename
            if dep_name not in seen_dep_names:
                seen_dep_names[dep_name] = True
                main_deps[dep_name] = "1.0.0"
                target_entries.append("""      "{dep_name}/1.0.0": {{
        "runtime": {{
          "{dll_name}": {{}}
        }}
      }}""".format(dep_name = dep_name, dll_name = dep_file.basename))
                library_entries.append("""    "{dep_name}/1.0.0": {{
      "type": "package",
      "serviceable": false,
      "sha512": "",
      "path": "."
    }}""".format(dep_name = dep_name))

    main_dep_lines = ['          "{}": "{}"'.format(k, v) for k, v in main_deps.items()]
    main_deps_str = ",\n".join(main_dep_lines)

    root_target_entry = """      "{name}/1.0.0": {{
        "dependencies": {{
{main_deps_str}
        }},
        "runtime": {{
          "{dll_name}": {{}}
        }}
      }}""".format(
        name = assembly,
        dll_name = main_dll.basename,
        main_deps_str = main_deps_str,
    )

    root_library_entry = """    "{name}/1.0.0": {{
      "type": "project",
      "serviceable": false,
      "sha512": ""
    }}""".format(name = assembly)

    all_target_entries = [root_target_entry] + target_entries
    all_library_entries = [root_library_entry] + library_entries

    deps_content = """{{
  "runtimeTarget": {{
    "name": ".NETCoreApp,Version=v{version_num}"
  }},
  "targets": {{
    ".NETCoreApp,Version=v{version_num}": {{
{targets}
    }}
  }},
  "libraries": {{
{libraries}
  }}
}}
""".format(
        version_num = version_num,
        targets = ",\n".join(all_target_entries),
        libraries = ",\n".join(all_library_entries),
    )

    # 3. Stamp target platform's native apphost template binary
    is_windows = "win" in toolchain.target_rid
    exe_file = ctx.actions.declare_file(ctx.label.name + (".exe" if is_windows else ""))
    # The apphost and the runner sit next to the app directory, which a name with a slash already includes.
    local_app_dir = ctx.label.name.rpartition("/")[2] + "_/"

    patcher_info = ctx.attr._patcher[CSharpInfo]
    patcher_dll = patcher_info.runtime_dll
    patcher_runtimeconfig = ctx.file._patcher_runtimeconfig

    patch_env = dict(toolchain.dotnet_env) if toolchain.dotnet_env else dict(SEALED_DOTNET_ENV)
    patch_env["DOTNET_ROOT"] = toolchain.dotnet_muxer.dirname
    is_win = "win" in toolchain.host_rid
    patch_env["PATH"] = "C:\\Windows\\System32;C:\\Windows" if is_win else "/usr/bin:/bin"

    # The apphost looks for .NET in the dotnet directory next to the app dll and nowhere else, so the
    # binary also runs as a build tool and straight from bazel-bin, where bazel run's DOTNET_ROOT
    # is not set. That directory is the runtime tree declared below.
    ctx.actions.run(
        toolchain = Label("//csharp:toolchain_type"),
        executable = toolchain.dotnet_muxer,
        # DOTNET_ROOT is the directory of the exec SDK's dotnet, so its host/fxr and shared runtime are inputs.
        inputs = depset(
            [toolchain.host_pack, patcher_dll, patcher_runtimeconfig] + ([toolchain.host_model] if toolchain.host_model else []),
            transitive = [toolchain.ref_pack, toolchain.runtime_pack] + ([toolchain.dotnet_runtime_files] if toolchain.dotnet_runtime_files else []),
        ),
        arguments = [
            "exec",
            "--runtimeconfig",
            patcher_runtimeconfig.path,
            patcher_dll.path,
            "--apphost-template=" + toolchain.host_pack.path,
            "--output=" + exe_file.path,
            "--assembly-name=" + (local_app_dir.replace("/", "\\") if is_windows else local_app_dir) + main_dll.basename,
            "--app-relative-dotnet=dotnet",
        ] + (["--host-model=" + toolchain.host_model.path] if toolchain.host_model else []),
        outputs = [exe_file],
        env = patch_env,
        mnemonic = "CSharpAppHostPatch",
        progress_message = "Stamping AppHost %{label}",
        use_default_shell_env = False,
    )

    dep_dlls = [f for f in transitive_runtime_dlls if f.basename != main_dll.basename]
    if dep_dlls:
        # Versions come from the dlls, so the host keeps a package assembly newer than the framework's copy.
        deps_json_template = ctx.actions.declare_file(ctx.label.name + "_deps_template/" + deps_json.basename)
        ctx.actions.write(output = deps_json_template, content = deps_content)
        versions_args = ctx.actions.args()
        versions_args.add_all(["exec", "--runtimeconfig", patcher_runtimeconfig, patcher_dll])
        versions_args.add("--deps-json=" + deps_json_template.path)
        versions_args.add("--output=" + deps_json.path)
        versions_args.add_all(dep_dlls, format_each = "--dll=%s")
        ctx.actions.run(
            toolchain = Label("//csharp:toolchain_type"),
            executable = toolchain.dotnet_muxer,
            inputs = depset(
                [deps_json_template, patcher_dll, patcher_runtimeconfig] + dep_dlls,
                transitive = [toolchain.runtime_pack] + ([toolchain.dotnet_runtime_files] if toolchain.dotnet_runtime_files else []),
            ),
            arguments = [versions_args],
            outputs = [deps_json],
            env = patch_env,
            mnemonic = "CSharpDepsJson",
            progress_message = "Writing deps.json %{label}",
            use_default_shell_env = False,
        )
    else:
        ctx.actions.write(
            output = deps_json,
            content = deps_content,
        )

    # 4. Assemble runfiles
    runfiles_files = [
        exe_file,
        main_dll,
        pdb,
        runtimeconfig_json,
        deps_json,
        target_muxer,
    ] + toolchain.runtime_pack.to_list()

    # The runner and the apphost look for these next to themselves, in <repo>/<package>/ of the runfiles plus any
    # directory in the target name. They are root symlinks so a target from another repository gets them too.
    prefix = _rlocation_path(ctx, exe_file).rpartition("/")[0] + "/"

    runfiles_symlinks = {}

    # One copy of each dll, the first in dependency order.
    runtime_dlls = {}
    for f in transitive_runtime_dlls:
        runtime_dlls.setdefault(f.basename, f)

    # Like dotnet build, each dependency's pdb sits next to its dll, so its stack frames get file and line.
    dep_pdbs = [f for f in csharp_info.transitive_pdbs.to_list() if f != pdb and f not in dropped]
    for f in runtime_dlls.values() + dep_pdbs:
        runfiles_symlinks[prefix + f.basename] = f

    # First wins: a cc_shared_library comes before the _solib_ copy from its runfiles, and in its own
    # package that copy would shadow the library at the same runfiles path.
    for f in csharp_info.transitive_native_libs.to_list():
        runfiles_symlinks.setdefault(prefix + f.basename, f)

    runfiles_symlinks[prefix + runtimeconfig_json.basename] = runtimeconfig_json
    runfiles_symlinks[prefix + deps_json.basename] = deps_json

    # The runtime laid out as a .NET root next to the app, in one directory output so a build lists
    # one path. Each link holds the real path of its file, since a link through execroot/external
    # dangles after a later build that needs other repos. Where the real path is inside the action
    # directory, as in the hermetic sandbox, the file is copied instead. A link to a generated tree
    # fails when a disk or remote cache leaves that tree undownloaded. The link has no "..", which
    # the Windows apphost would resolve against the bazel-bin path without following its junction.
    # The patcher makes the links, so the action needs no shell on any exec platform.
    extra_output_files = []
    layout = _runtime_layout(toolchain.runtime_pack.to_list(), ["Microsoft.NETCore.App"] + frameworks)

    # A library test runs vstest on this muxer. Next to the app it would collide with a target named dotnet.
    layout[target_muxer.basename] = target_muxer
    dotnet_tree = ctx.actions.declare_directory(app_dir + "dotnet")
    link_list = ctx.actions.args()
    link_list.set_param_file_format("multiline")
    link_list.use_param_file("--link-list=%s", use_always = True)
    for rel, f in layout.items():
        link_list.add(rel)
        link_list.add(f.path)
    ctx.actions.run(
        toolchain = Label("//csharp:toolchain_type"),
        executable = toolchain.dotnet_muxer,
        inputs = depset(
            [patcher_dll, patcher_runtimeconfig] + layout.values(),
            transitive = [toolchain.dotnet_runtime_files if toolchain.dotnet_runtime_files else toolchain.runtime_pack],
        ),
        arguments = ["exec", "--runtimeconfig", patcher_runtimeconfig.path, patcher_dll.path, "--link-tree=" + dotnet_tree.path, link_list],
        outputs = [dotnet_tree],
        env = patch_env,
        mnemonic = "CSharpRuntimeTree",
        progress_message = "Linking the runtime for %{label}",
        use_default_shell_env = False,
    )
    extra_output_files.append(dotnet_tree)
    # Everything the rule puts in the app dir, which content must not land on. The apphost sits next to it in the runfiles.
    app_files = {f.basename: f for f in [main_dll, pdb, csharp_info.compile_ref, csharp_info.xml_doc, runtimeconfig_json, deps_json, exe_file, dotnet_tree] if f}
    native_libs = csharp_info.transitive_native_libs.to_list()
    app_links = [(f.basename, f) for f in runtime_dlls.values() + dep_pdbs + native_libs]

    # A cc_shared_library finds its dynamic_deps through a RUNPATH of $ORIGIN/<name>.runfiles/<rlocation>,
    # the one entry that holds wherever the library is placed. Windows finds them next to the app instead.
    solibs = [f for f in native_libs if "/_solib_" in "/" + f.short_path and f.extension != "dll"]
    for lib in native_libs:
        if lib.extension != "dll" and lib not in solibs:
            app_links += [(lib.basename + ".runfiles/" + _rlocation_path(ctx, f), f) for f in solibs if f.basename != lib.basename]
    for path, f in app_links:
        if path not in app_files:
            app_files[path] = f
            runfiles_symlinks.setdefault(prefix + path, f)
            declared = ctx.actions.declare_file(app_dir + path)
            ctx.actions.symlink(output = declared, target_file = f)
            extra_output_files.append(declared)

    # The runtime looks for satellite assemblies in a directory named after the culture, like fr/Name.resources.dll.
    for f in csharp_info.transitive_satellites.to_list():
        dest = f.dirname.rsplit("/", 1)[-1] + "/" + f.basename
        if dest not in app_files:
            app_files[dest] = f
            runfiles_symlinks[prefix + dest] = f
            if f.dirname == main_dll.dirname + "/" + dest.split("/")[0]:
                extra_output_files.append(f)
            else:
                declared = ctx.actions.declare_file(app_dir + dest)
                ctx.actions.symlink(output = declared, target_file = f)
                extra_output_files.append(declared)

    launcher_dll = None
    if is_test and getattr(ctx.attr, "target_type", "exe") == "library":
        launcher_dll = ctx.attr._vstest_launcher[CSharpInfo].runtime_dll
        runfiles_files.append(launcher_dll)
        runfiles_symlinks[prefix + launcher_dll.basename] = launcher_dll

        # The testhost only loads *TestAdapter.dll files from the test dll's own dir. A runtime dll
        # with the same name wins, as MSTest ships some dlls in both lib/ and build/.
        for f in csharp_info.transitive_test_runtime_dlls.to_list():
            if f.basename not in app_files:
                app_files[f.basename] = f
                runfiles_symlinks[prefix + f.basename] = f
                declared = ctx.actions.declare_file(app_dir + f.basename)
                ctx.actions.symlink(output = declared, target_file = f)
                extra_output_files.append(declared)

    # The target's own files win over a dependency's file at the same path, like dotnet build, where
    # CopyConflictingTransitiveContent is false.
    own = own_content(ctx)
    own_paths = {entry.path: True for entry in own}
    content_paths = {}
    # A library built for two frameworks brings its content twice, and only the kept copy's lands.
    deps_content = [e for e in csharp_info.transitive_content.to_list() if e.path not in own_paths and e.dll not in dropped]
    for entry in own + deps_content:
        # A path under the runtime tree clashes with the tree itself.
        parts = entry.path.split("/")
        for clash in ["/".join(parts[:i]) for i in range(1, len(parts) + 1)]:
            if clash in app_files:
                fail("content file {} and {} both land at {}. Use copy_to_output to give the content file another path.".format(
                    entry.file.short_path,
                    app_files[clash].short_path,
                    clash,
                ))
        if entry.path in content_paths:
            placed = content_paths[entry.path]

            # The same file from another configuration, such as a prebuilt library's content seen by two frameworks.
            if (placed.owner, placed.short_path) == (entry.file.owner, entry.file.short_path):
                continue
            fail("content files {} and {} both land at {}. Use copy_to_output to give one another path.".format(
                content_paths[entry.path].short_path,
                entry.file.short_path,
                entry.path,
            ))
        content_paths[entry.path] = entry.file
        runfiles_symlinks[prefix + entry.path] = entry.file
        declared = ctx.actions.declare_file(app_dir + entry.path)
        ctx.actions.symlink(output = declared, target_file = entry.file)
        extra_output_files.append(declared)

    # Without its own testhost, vstest falls back to the SDK's, whose deps.json points into a NuGet
    # cache the test never sees, so the run aborts on the first testhost dependency it can't find.
    if launcher_dll and prefix + "testhost.dll" not in runfiles_symlinks:
        fail("{} is a library test with no testhost.dll next to it. Add Microsoft.NET.Test.Sdk to deps.".format(ctx.label))

    coverlet_dll = ""
    coverage_includes = []
    if is_test and ctx.configuration.coverage_enabled:
        # Coverlet finds symbols next to each assembly.
        # The app dir gets them too, since Windows runs tests without a runfiles tree by default.
        coverage_files = {}
        for dep in ctx.attr.deps:
            if InstrumentedFilesInfo in dep:
                for f in dep[InstrumentedFilesInfo].metadata_files.to_list():
                    if f in dropped:
                        continue
                    coverage_files[f.basename] = f
                    if f.extension == "pdb":
                        coverage_includes.append(f.basename[:-len(".pdb")])
        for f in ctx.files._coverlet:
            # Keep the package layout so runtimes/<rid> copies never shadow the portable ones.
            coverage_files["coverlet/" + f.short_path.split("tools/net8.0/any/", 1)[1]] = f
            if f.basename == "coverlet.console.dll":
                coverlet_dll = "coverlet/" + f.basename
        if ctx.coverage_instrumented():
            # With --instrument_test_targets the test's own pdb goes next to its dll in runfiles too.
            # The app dir already holds it.
            runfiles_symlinks[prefix + pdb.basename] = pdb
            coverage_includes.append(pdb.basename[:-len(".pdb")])
        # Instrument only Bazel-built assemblies, never the test frameworks that ship pdbs.
        # An empty list would mean every assembly, so match none instead. Coverlet drops a filter with
        # any character outside [A-Za-z0-9_.], and '?' is a regex quantifier there, so those become '*'.
        coverage_includes = [
            "[%s]*" % "".join([c if c.isalnum() or c in "._" else "*" for c in n.elems()])
            for n in {n: None for n in coverage_includes}
        ] or ["[__none__]*"]
        for dest, f in coverage_files.items():
            runfiles_symlinks[prefix + dest] = f
            if dest not in app_files:
                declared = ctx.actions.declare_file(app_dir + dest)
                ctx.actions.symlink(output = declared, target_file = f)
                extra_output_files.append(declared)

    target_type = getattr(ctx.attr, "target_type", "exe")
    executable_file = exe_file
    if is_test:
        runner_ext = ".bat" if is_windows else ".sh"
        runner_file = ctx.actions.declare_file(ctx.label.name + "_runner" + runner_ext)
        vstest_path = toolchain.vstest_dll.path if toolchain.vstest_dll else ""

        # vstest runs from its package directory in the runfiles, next to the files it loads. The runner sits
        # in the prefix directory, so the runfiles root is one level up per segment of it.
        to_root = "../" * prefix.count("/")
        vstest_rlocation = _rlocation_path(ctx, toolchain.vstest_dll) if vstest_path else ""
        dotnet_path = target_muxer.path
        dotnet_bin = local_app_dir + "dotnet/" + target_muxer.basename
        test_filter = getattr(ctx.attr, "test_filter", "")

        coverage_script = None
        if is_windows and coverlet_dll:
            # cmd can't rewrite the LCOV paths, so a PowerShell script next to the runner runs Coverlet.
            coverage_script = ctx.actions.declare_file(ctx.label.name + "_coverage.ps1")
            ctx.actions.write(
                output = coverage_script,
                content = _WINDOWS_COVERAGE_PS1.replace(
                    "@INCLUDES@",
                    ", ".join(["'%s'" % i.replace("'", "''") for i in coverage_includes]),
                ),
            )
            runfiles_files.append(coverage_script)
            extra_output_files.append(coverage_script)

        if is_windows:
            runner_content = """@echo off
setlocal enabledelayedexpansion
set SCRIPT_DIR=%~dp0
set DOTNET_ROOT=%SCRIPT_DIR%
set DOTNET_MULTILEVEL_LOOKUP=0
set DOTNET_SKIP_FIRST_TIME_EXPERIENCE=1
set DOTNET_CLI_TELEMETRY_OPTOUT=1
set DOTNET_NOLOGO=1
set VBCSCOMPILER_TTL=0
set MSBUILDDISABLENODEREUSE=1
if not defined DOTNET_SYSTEM_GLOBALIZATION_INVARIANT set DOTNET_SYSTEM_GLOBALIZATION_INVARIANT=1
rem Processes started in the same second draw the same %RANDOM%, so retry until mkdir makes a new directory.
set SCRATCH_TRIES=0
:make_scratch
set /a SCRATCH_TRIES+=1
set SCRATCH=%TEMP%\\.dotnet_scratch_%RANDOM%
mkdir "%SCRATCH%" 2>nul || if !SCRATCH_TRIES! lss 100 goto make_scratch
set DOTNET_CLI_HOME=%SCRATCH%
set HOME=%SCRATCH%
set USERPROFILE=%SCRATCH%
set APPDATA=%SCRATCH%

set DOTNET_BIN=%SCRIPT_DIR%{dotnet_bin_win}
set VSTEST_DLL=%SCRIPT_DIR%{vstest_runfile}
set EXE_PATH=%SCRIPT_DIR%{exe_name}
set MAIN_DLL_PATH=%SCRIPT_DIR%{main_dll_name}
set LAUNCHER_DLL=%SCRIPT_DIR%{launcher_name}
set RUNTIMECONFIG=%SCRIPT_DIR%{runtimeconfig_name}

rem Outside the runfiles tree the runtime config is missing, though the dotnet tree sits next to the runner.
if not exist "!RUNTIMECONFIG!" (
    if defined RUNFILES_MANIFEST_FILE if exist "%RUNFILES_MANIFEST_FILE%" (
        for /f "usebackq tokens=1* delims= " %%A in ("%RUNFILES_MANIFEST_FILE%") do (
            set "R_KEY=%%A"
            if "!R_KEY:~-{dotnet_bin_len}!"=="/{dotnet_bin}" (
                if exist "%%B" set "DOTNET_BIN=%%B"
            )
            if "!R_KEY:~-{dotnet_dir_len}!"=="/{dotnet_dir}" (
                if exist "%%B\\{muxer}" set "DOTNET_BIN=%%B\\{muxer}"
            )
            if "!R_KEY:~-19!"=="/vstest.console.dll" (
                if exist "%%B" set "VSTEST_DLL=%%B"
            )
            rem The muxer in a test named dotnet ends like the apphost.
            if "!R_KEY:~-{exe_name_len}!"=="/{exe_name}" if not "!R_KEY:~-{dotnet_bin_len}!"=="/{dotnet_bin}" (
                if exist "%%B" set "EXE_PATH=%%B"
            )
            if "!R_KEY:~-{main_dll_len}!"=="/{main_dll_name}" (
                if exist "%%B" set "MAIN_DLL_PATH=%%B"
            )
            if "!R_KEY:~-{launcher_len}!"=="/{launcher_name}" (
                if exist "%%B" set "LAUNCHER_DLL=%%B"
            )
            if "!R_KEY:~-{runtimeconfig_len}!"=="/{runtimeconfig_name}" (
                if exist "%%B" set "RUNTIMECONFIG=%%B"
            )
        )
    )
)

if not exist "!DOTNET_BIN!" set DOTNET_BIN={dotnet_path}
if not exist "!VSTEST_DLL!" set VSTEST_DLL={vstest_path}

for %%I in ("!DOTNET_BIN!") do (
    set "DOTNET_DIR=%%~dpI"
    if exist "!DOTNET_DIR!dotnet.exe" (
        set "DOTNET_ROOT=!DOTNET_DIR!"
        if "!DOTNET_ROOT:~-1!"=="\\" set "DOTNET_ROOT=!DOTNET_ROOT:~0,-1!"
    )
)

rem Read the filter with delayed expansion so an exclamation mark in it stays put.
set "FILTER=!TESTBRIDGE_TEST_ONLY!"
if "!FILTER!"=="" set "FILTER={test_filter}"
if defined COVERAGE_DIR if exist "%SCRIPT_DIR%{coverage_script}" if not "{coverlet_dll}"=="" (
    powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "%SCRIPT_DIR%{coverage_script}" "!DOTNET_BIN!" "!MAIN_DLL_PATH!" "!VSTEST_DLL!" "!LAUNCHER_DLL!" "!RUNTIMECONFIG!" "{target_type}" %*
    set EXIT_CODE=!ERRORLEVEL!
    rmdir /s /q "%SCRATCH%" 2>nul
    exit /b !EXIT_CODE!
)
if "{target_type}"=="library" (
    "!DOTNET_BIN!" exec --runtimeconfig "!RUNTIMECONFIG!" "!LAUNCHER_DLL!" "!VSTEST_DLL!" "!MAIN_DLL_PATH!" "!FILTER!" %*
) else (
    if not "!FILTER!"=="" set "TESTBRIDGE_TEST_ONLY=!FILTER!"
    "!EXE_PATH!" %*
)
set EXIT_CODE=%ERRORLEVEL%
rmdir /s /q "%SCRATCH%" 2>nul
exit /b %EXIT_CODE%
""".format(
                coverage_script = coverage_script.basename if coverage_script else "",
                coverlet_dll = coverlet_dll,
                dotnet_bin = dotnet_bin,
                dotnet_bin_len = len(dotnet_bin) + 1,
                dotnet_bin_win = dotnet_bin.replace("/", "\\"),
                dotnet_dir = app_dir + "dotnet",
                dotnet_dir_len = len(app_dir + "dotnet") + 1,
                dotnet_path = dotnet_path,
                exe_name = exe_file.basename,
                exe_name_len = len(exe_file.basename) + 1,
                launcher_len = len(ctx.attr._vstest_launcher[CSharpInfo].runtime_dll.basename) + 1,
                launcher_name = ctx.attr._vstest_launcher[CSharpInfo].runtime_dll.basename,
                main_dll_len = len(main_dll.basename) + 1,
                main_dll_name = main_dll.basename,
                muxer = target_muxer.basename,
                runtimeconfig_len = len(runtimeconfig_json.basename) + 1,
                runtimeconfig_name = runtimeconfig_json.basename,
                target_type = target_type,
                # The line also expands !FILTER!, so cmd reads ^ and ! as escapes in it.
                test_filter = test_filter.replace("%", "%%").replace("^", "^^").replace("!", "^!"),
                vstest_path = vstest_path,
                vstest_runfile = (to_root + vstest_rlocation).replace("/", "\\"),
            )
        else:
            runner_content = """#!/usr/bin/env bash
set -e

DIR="$(cd "$(dirname "${{BASH_SOURCE[0]}}")" && pwd)"
export DOTNET_ROOT="$DIR/{local_app_dir}dotnet"
export DOTNET_MULTILEVEL_LOOKUP=0
export DOTNET_SKIP_FIRST_TIME_EXPERIENCE=1
export DOTNET_CLI_TELEMETRY_OPTOUT=1
export DOTNET_NOLOGO=1
export VBCSCOMPILER_TTL=0
export MSBUILDDISABLENODEREUSE=1
export DOTNET_SYSTEM_GLOBALIZATION_INVARIANT="${{DOTNET_SYSTEM_GLOBALIZATION_INVARIANT:-1}}"
SCRATCH="${{TMPDIR:-/tmp}}/.dotnet_scratch_$$"
mkdir -p "$SCRATCH"
export DOTNET_CLI_HOME="$SCRATCH"
export HOME="$SCRATCH"
export USERPROFILE="$SCRATCH"
export APPDATA="$SCRATCH"
# .NET 8.0.32, 9.0.21 and 10.0.13 keep named mutexes under XDG_RUNTIME_DIR or HOME, and Bazel unsets the former.
export XDG_RUNTIME_DIR="$SCRATCH"

FILTER="${{TESTBRIDGE_TEST_ONLY:-{test_filter}}}"

DOTNET_BIN="$DIR/{dotnet_bin}"
VSTEST_DLL="$DIR/{vstest_runfile}"
EXE_PATH="$DIR/{exe_name}"
MAIN_DLL_PATH="$DIR/{main_dll_name}"
LAUNCHER_DLL="$DIR/{launcher_name}"
RUNTIMECONFIG="$DIR/{runtimeconfig_name}"

# Outside the runfiles tree the runtime config is missing, though the dotnet tree sits next to the runner.
if [ ! -f "$RUNTIMECONFIG" ] && [ -n "${{RUNFILES_MANIFEST_FILE:-}}" ] && [ -f "$RUNFILES_MANIFEST_FILE" ]; then
    while read -r rpath target; do
        case "$rpath" in
            */{dotnet_bin}) [ -f "$target" ] && DOTNET_BIN="$target" ;;
            */{app_dir}dotnet) [ -f "$target/{muxer}" ] && DOTNET_BIN="$target/{muxer}" ;;
            */vstest.console.dll) [ -f "$target" ] && VSTEST_DLL="$target" ;;
            */{exe_name}) [ -f "$target" ] && EXE_PATH="$target" ;;
            */{main_dll_name}) [ -f "$target" ] && MAIN_DLL_PATH="$target" ;;
            */{launcher_name}) [ -f "$target" ] && LAUNCHER_DLL="$target" ;;
            */{runtimeconfig_name}) [ -f "$target" ] && RUNTIMECONFIG="$target" ;;
        esac
    done < "$RUNFILES_MANIFEST_FILE"
    if [ -f "$DOTNET_BIN" ]; then
        export DOTNET_ROOT="$(cd "$(dirname "$DOTNET_BIN")" && pwd)"
    fi
fi

if [ ! -f "$DOTNET_BIN" ]; then
    DOTNET_BIN="{dotnet_path}"
fi

if [ ! -f "$VSTEST_DLL" ]; then
    VSTEST_DLL="{vstest_path}"
fi

COVERLET_DLL="$DIR/{coverlet_dll}"
if [ -n "${{COVERAGE_DIR:-}}" ] && [ -f "$COVERLET_DLL" ]; then
    # Coverlet instruments assemblies in place, so run from a writable copy.
    APP_DIR="$SCRATCH/app"
    mkdir -p "$APP_DIR"
    for f in "$(dirname "$MAIN_DLL_PATH")"/*.dll "$(dirname "$MAIN_DLL_PATH")"/*.pdb "$(dirname "$MAIN_DLL_PATH")"/*.json; do
        [ -e "$f" ] || continue
        [ "$(basename "$f")" = vstest.console.dll ] || cp -L "$f" "$APP_DIR/"
    done
    chmod -R u+w "$APP_DIR"
    MAIN_DLL_PATH="$APP_DIR/$(basename "$MAIN_DLL_PATH")"
fi

if [ "{target_type}" = "library" ]; then
    set -- exec --runtimeconfig "$RUNTIMECONFIG" "$LAUNCHER_DLL" "$VSTEST_DLL" "$MAIN_DLL_PATH" "$FILTER" "$@"
    TEST_BIN="$DOTNET_BIN"
else
    if [ -n "$FILTER" ]; then
        export TESTBRIDGE_TEST_ONLY="$FILTER"
    fi
    TEST_BIN="$EXE_PATH"
    if [ -n "${{APP_DIR:-}}" ]; then
        set -- exec "$MAIN_DLL_PATH" "$@"
        TEST_BIN="$DOTNET_BIN"
    fi
fi

# set -e would exit before the cleanup below, so capture the test's exit code.
EXIT_CODE=0
if [ -n "${{APP_DIR:-}}" ]; then
    # Coverlet splits --targetargs like a command line, so quote each argument.
    TARGET_ARGS=""
    for a in "$@"; do
        TARGET_ARGS="$TARGET_ARGS \\"$(printf '%s' "$a" | sed 's/"/\\\\"/g')\\""
    done
    "$DOTNET_BIN" exec --roll-forward LatestMajor "$COVERLET_DLL" "$MAIN_DLL_PATH" \\
        --target "$TEST_BIN" --targetargs "$TARGET_ARGS" \\
        --exclude-assemblies-without-sources None \\
        {coverage_includes} \\
        --include-test-assembly \\
        --format lcov --output "$SCRATCH/coverlet.info" || EXIT_CODE=$?
    # Coverlet reports the absolute paths the compiler saw. Map each to its exec path in the manifest.
    awk 'NR == FNR {{ srcs[$0]; next }}
        /^SF:/ {{
            p = substr($0, 4); best = ""
            for (s in srcs) if (length(s) > length(best) && (p == s || substr(p, length(p) - length(s)) == "/" s)) best = s
            if (best != "") $0 = "SF:" best
        }}
        # Bazel splits FN and FNDA at every comma, so keep only the one before the method name.
        /^FN(DA)?:[^,]*,/ {{
            i = index($0, ","); name = substr($0, i + 1); gsub(/,/, ";", name)
            $0 = substr($0, 1, i) name
        }}
        {{ print }}' "$COVERAGE_MANIFEST" "$SCRATCH/coverlet.info" > "$COVERAGE_DIR/coverlet.dat"
else
    "$TEST_BIN" "$@" || EXIT_CODE=$?
fi

rm -rf "$SCRATCH"
exit $EXIT_CODE
""".format(
                app_dir = app_dir,
                coverage_includes = " ".join(["--include '%s'" % i.replace("'", "'\\''") for i in coverage_includes]),
                coverlet_dll = coverlet_dll,
                dotnet_bin = dotnet_bin,
                dotnet_path = dotnet_path,
                exe_name = exe_file.basename,
                launcher_name = ctx.attr._vstest_launcher[CSharpInfo].runtime_dll.basename,
                local_app_dir = local_app_dir,
                main_dll_name = main_dll.basename,
                muxer = target_muxer.basename,
                runtimeconfig_name = runtimeconfig_json.basename,
                target_type = target_type,
                test_filter = test_filter,
                vstest_path = vstest_path,
                vstest_runfile = to_root + vstest_rlocation,
            )

        ctx.actions.write(
            output = runner_file,
            content = runner_content,
            is_executable = True,
        )
        executable_file = runner_file
        runfiles_files.append(runner_file)
        if toolchain.vstest_dll:
            runfiles_files.append(toolchain.vstest_dll)

    runfiles = ctx.runfiles(
        files = runfiles_files + extra_output_files,
        root_symlinks = runfiles_symlinks,
        transitive_files = depset(
            transitive_runtime_dlls +
            csharp_info.transitive_native_libs.to_list(),
            transitive = [toolchain.vstest_files] if is_test and toolchain.vstest_files else [],
        ),
    ).merge(library_runfiles(ctx, list(ctx.attr.deps) + list(ctx.attr.exports)))

    providers = [
        DefaultInfo(
            executable = executable_file,
            files = depset([executable_file, main_dll, pdb, runtimeconfig_json, deps_json] + ([csharp_info.xml_doc] if csharp_info.xml_doc else []) + extra_output_files),
            runfiles = runfiles,
        ),
        csharp_info,
    ] + [p for p in compile_providers if type(p) == "InstrumentedFilesInfo"]

    # The apphost template comes from the newest version, so the runtime's repository is the owner of its files.
    runtime_owner = toolchain.runtime_pack.to_list()[0].owner
    pack_ws = getattr(runtime_owner, "workspace_name", "") or getattr(runtime_owner, "repo_name", "")
    dotnet_root_rel = "../" + pack_ws if pack_ws else target_muxer.dirname

    if is_test:
        test_env = dict(toolchain.dotnet_env) if toolchain.dotnet_env else dict(SEALED_DOTNET_ENV)
        for k, v in ctx.attr.env.items():
            test_env[k] = ctx.expand_location(v, targets = ctx.attr.data + ctx.attr.deps)
        test_env["DOTNET_ROOT"] = dotnet_root_rel
        providers.append(
            testing.TestEnvironment(
                environment = test_env,
                inherited_environment = list(getattr(ctx.attr, "env_inherit", [])),
            ),
        )
    else:
        # The apphost finds the runtime through DOTNET_ROOT, so bazel run needs it too.
        run_dotnet_root = dotnet_root_rel
        if is_windows:
            # Windows has no runfiles tree by default, and then bazel run starts in <exe>.runfiles
            # instead of <exe>.runfiles/<workspace>. Windows resolves ".." without touching the disk,
            # so going through <workspace>/.. reaches the execroot from either one.
            run_dotnet_root = ctx.workspace_name + "/" + "../" * (len(exe_file.path.split("/")) + 1) + runtime_owner.workspace_root
        # The web and worker hosts default the content root to the working directory, which bazel run
        # sets to the runfiles root. "." resolves against the app's own directory, where content lands.
        run_env = {"DOTNET_CONTENTROOT": "."} if ctx.attr.sdk != "Microsoft.NET.Sdk" else {}
        for k, v in ctx.attr.env.items():
            run_env[k] = ctx.expand_location(v, targets = ctx.attr.data + ctx.attr.deps)
        run_env["DOTNET_ROOT"] = run_dotnet_root
        providers.append(RunEnvironmentInfo(environment = run_env))

    return providers

# Runs a test under Coverlet on Windows and writes Bazel's coverlet.dat. Mirrors the sh runner.
_WINDOWS_COVERAGE_PS1 = """param($Dotnet, $MainDll, $Vstest, $Launcher, $RuntimeConfig, $TargetType)
$ErrorActionPreference = "Stop"
# The filter comes from the runner's environment, so an empty one can't shift the arguments after it.
$Filter = $env:FILTER

function Quote([string]$a) {
    '"' + ($a -replace '(\\\\*)"', '$1$1\\"' -replace '(\\\\+)$', '$1$1') + '"'
}

# Coverlet instruments assemblies in place, so run from a writable copy.
$src = Split-Path -Parent $MainDll
$app = Join-Path $env:SCRATCH "app"
New-Item -ItemType Directory -Force -Path $app | Out-Null
Get-ChildItem -LiteralPath $src -File | Where-Object { (".dll", ".pdb", ".json" -contains $_.Extension) -and $_.Name -ne "vstest.console.dll" } | ForEach-Object {
    $dest = Join-Path $app $_.Name
    Copy-Item -LiteralPath $_.FullName -Destination $dest
    (Get-Item -LiteralPath $dest).IsReadOnly = $false
}
$appDll = Join-Path $app (Split-Path -Leaf $MainDll)

$target = @("exec")
if ($TargetType -eq "library") {
    $target += @("--runtimeconfig", $RuntimeConfig, $Launcher, $Vstest, $appDll, $Filter)
    $target += $args
} else {
    if ($Filter) { $env:TESTBRIDGE_TEST_ONLY = $Filter }
    $target += $appDll
    $target += $args
}

$info = Join-Path $env:SCRATCH "coverlet.info"
$coverlet = @(
    "exec", "--roll-forward", "LatestMajor", (Join-Path $src "coverlet\\coverlet.console.dll"), $appDll,
    "--target", $Dotnet, "--targetargs", (($target | ForEach-Object { Quote $_ }) -join " "),
    "--exclude-assemblies-without-sources", "None", "--include-test-assembly",
    "--format", "lcov", "--output", $info
)
foreach ($include in @(@INCLUDES@)) { $coverlet += @("--include", $include) }
$psi = New-Object System.Diagnostics.ProcessStartInfo $Dotnet
$psi.Arguments = ($coverlet | ForEach-Object { Quote $_ }) -join " "
$psi.UseShellExecute = $false
$process = [System.Diagnostics.Process]::Start($psi)
$process.WaitForExit()

# Coverlet reports the absolute paths the compiler saw. Map each to its exec path in the manifest.
$srcs = @(Get-Content -LiteralPath $env:COVERAGE_MANIFEST | Where-Object { $_ })
$lines = foreach ($line in [System.IO.File]::ReadAllLines($info)) {
    if ($line.StartsWith("SF:")) {
        $p = $line.Substring(3).Replace("\\", "/")
        $best = ""
        foreach ($s in $srcs) {
            if ($s.Length -gt $best.Length -and ($p -eq $s -or $p.EndsWith("/" + $s))) { $best = $s }
        }
        if ($best) { $line = "SF:" + $best }
    } elseif ($line -match "^FN(DA)?:[^,]*,") {
        # Bazel splits FN and FNDA at every comma, so keep only the one before the method name.
        $i = $line.IndexOf(",")
        $line = $line.Substring(0, $i + 1) + $line.Substring($i + 1).Replace(",", ";")
    }
    $line
}
[System.IO.File]::WriteAllText((Join-Path $env:COVERAGE_DIR "coverlet.dat"), (($lines -join "`n") + "`n"))
exit $process.ExitCode
"""

def _csharp_binary_impl(ctx):
    return _binary_common_impl(ctx, is_test = False)

def _csharp_test_impl(ctx):
    return _binary_common_impl(ctx, is_test = True)

_BINARY_ATTRS = {
    "_target_framework_flag": TARGET_FRAMEWORK_FLAG_ATTR,
    "_patcher": attr.label(
        cfg = "exec",
        default = Label("//csharp/private/tools:apphost_patcher"),
        doc = "Host executable for application host binary patching.",
    ),
    "_patcher_runtimeconfig": attr.label(
        allow_single_file = True,
        cfg = "exec",
        default = Label("//csharp/private/tools:apphost_patcher_runtimeconfig"),
        doc = "Runtime configuration file for patcher executable.",
    ),
    "additional_compiler_options": attr.string_list(
        default = [],
        doc = ADDITIONAL_COMPILER_OPTIONS_DOC,
    ),
    "additional_files": attr.label_list(
        allow_files = True,
        default = [],
        doc = ADDITIONAL_FILES_DOC,
    ),
    "allow_unsafe_blocks": attr.bool(
        default = False,
        doc = ALLOW_UNSAFE_BLOCKS_DOC,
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
    "native_libs": attr.label_list(
        allow_files = True,
        default = [],
        doc = NATIVE_LIBS_DOC,
    ),
    "editorconfig_files": attr.label_list(
        allow_files = True,
        default = [],
        doc = EDITORCONFIG_FILES_DOC,
    ),
    "env": attr.string_dict(
        default = {},
        doc = "Environment variables for `bazel run` of a binary and `bazel test` of a test. Values expand `$(rlocationpath)` and the other location functions for labels in `data` and `deps`. Tests run in .NET globalization invariant mode (`DOTNET_SYSTEM_GLOBALIZATION_INVARIANT=1`) so they pass on hosts without ICU. Set it to `0` here to test culture specific behavior with the host's ICU data.",
    ),
    "exports": attr.label_list(
        default = [],
        doc = "Dependencies exported to downstream consumers.",
        providers = [[CSharpInfo]],
    ),
    "nowarn": attr.string_list(
        default = [],
        doc = "Compiler diagnostic codes to suppress.",
    ),
    "content": attr.label_list(
        allow_files = True,
        default = [],
        doc = "Static files placed next to the assembly at their path relative to their package, so " +
              "`wwwroot/css/app.css` lands at `wwwroot/css/app.css`. Same as MSBuild `Content` items " +
              "with `CopyToOutputDirectory`. The `content` of libraries this target depends on lands the " +
              "same way, and this target's own file wins when both use one path. Two libraries with different " +
              "files at one path fail at analysis. Use `copy_to_output` to pick another path.",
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
    "usings": attr.string_list(
        default = [],
        doc = USINGS_DOC,
    ),
    "warn_as_error": attr.bool(
        default = False,
        doc = "Treat compiler warnings as errors.",
    ),
    "warning_level": attr.int(
        default = -1,
        doc = WARNING_LEVEL_DOC,
    ),
    "sdk": attr.string(
        default = "Microsoft.NET.Sdk",
        doc = SDK_DOC,
        values = [
            "Microsoft.NET.Sdk",
            "Microsoft.NET.Sdk.Web",
            "Microsoft.NET.Sdk.Worker",
        ],
    ),
    "srcs": attr.label_list(
        allow_files = [".cs"],
        default = [],
        doc = "C# source files to compile.",
    ),
    "target_framework": attr.string(
        default = "",
        doc = TARGET_FRAMEWORK_DOC,
        values = [""] + TARGET_FRAMEWORKS,
    ),
    "target_type": attr.string(
        default = "exe",
        doc = "Compiler target type output flag.",
    ),
}

csharp_binary = rule(
    doc = """Compiles a C# executable and stamps the native application host binary.

The app runs on the toolchain's .NET runtime without an installed .NET, under `bazel run`, as a tool in
`genrule`, `run_binary` or another rule's action, and straight from `bazel-bin`, on every platform and
for every `target_framework`. The binary's `<name>_/dotnet` directory holds links to the runtime files, and the
apphost looks there and nowhere else, so `DOTNET_ROOT` and an installed .NET never matter. The
apphost comes from the newest configured .NET version, which must be .NET 9 or later. The runtime, its `dotnet` and
the apphost are the target platform's, so a cross build doesn't download that platform's SDK. `deps.json` and
`runtimeconfig.json` stay framework dependent. A copy of the binary outside `bazel-bin` needs its
`<name>_` directory with it.

On Linux, .NET keeps the files behind a named `Mutex` or `Semaphore` under `XDG_RUNTIME_DIR`, and a Bazel
action doesn't have that variable. A tool that opens one, itself or through a library like log4net, then fails
in a sandboxed action with `System.IO.IOException: Read-only file system` on a path under `~/.dotnet/corefx`.
Give its action a writable directory: `env = {"XDG_RUNTIME_DIR": "/tmp"}` on `run_binary`, or a `genrule`
`cmd` that starts with `XDG_RUNTIME_DIR=$${TMPDIR:-/tmp}`.

With `sdk` set to `Microsoft.NET.Sdk.Web` or `Microsoft.NET.Sdk.Worker`, `bazel run` also sets `DOTNET_CONTENTROOT`
to the app's own directory, where `content` files land, so `appsettings.json` and `wwwroot` load as they
do from a `dotnet publish` folder. A value in `env`, or a content root the app sets itself, wins.
""",
    implementation = _csharp_binary_impl,
    attrs = _BINARY_ATTRS,
    cfg = target_framework_transition,
    executable = True,
    toolchains = [CSHARP_TOOLCHAIN],
)

_TEST_ATTRS = dict(_BINARY_ATTRS)
_TEST_ATTRS.update({
    "target_type": attr.string(
        default = "exe",
        doc = "`\"exe\"` runs the program's `Main` as the test. `\"library\"` runs the assembly's tests under VSTest.",
    ),
    "_vstest_launcher": attr.label(
        default = Label("//csharp/private/tools:vstest_launcher"),
        doc = "Runs library mode tests under vstest, sharded, with JUnit results.",
        providers = [CSharpInfo],
    ),
    "_coverlet": attr.label(
        allow_files = True,
        default = Label("//csharp/private:coverlet"),
        doc = "Coverlet console files, empty unless collecting coverage.",
    ),
    "_lcov_merger": attr.label(
        cfg = "exec",
        default = configuration_field(fragment = "coverage", name = "output_generator"),
        doc = "Bazel coverage output generator that merges LCOV reports.",
    ),
    "env_inherit": attr.string_list(
        default = [],
        doc = "Environment variables inherited from client environment.",
    ),
    "test_filter": attr.string(
        default = "",
        doc = "Default test filter, overridden by `--test_filter`. In library mode it is a VSTest " +
              "[filter](https://learn.microsoft.com/dotnet/core/testing/selective-unit-tests), such as " +
              "`TestCategory=Fast` or `FullyQualifiedName~Parser`.",
    ),
})

csharp_test = rule(
    doc = """Compiles and executes a C# test binary under the Bazel test harness.

A test runs in one of two ways, picked by `target_type`:

- `"exe"` (the default) builds a program and runs its `Main`. A nonzero exit code fails the test.
  The program owns everything else: it gets `test_filter` in `TESTBRIDGE_TEST_ONLY`, and with
  `shard_count` it reads `TEST_TOTAL_SHARDS` and `TEST_SHARD_INDEX` and must touch
  `TEST_SHARD_STATUS_FILE`. It may write JUnit XML to `XML_OUTPUT_FILE`.
- `"library"` builds a test assembly and runs it under VSTest, the runner behind `dotnet test`.
  Depend on `Microsoft.NET.Test.Sdk` and a test framework with its adapter from NuGet, such as
  `MSTest.TestFramework` with `MSTest.TestAdapter` or `xunit` with `xunit.runner.visualstudio`.
  The rule finds the adapter, fails when no test runs, splits the test cases across `shard_count`
  shards, and writes one `<testcase>` per test to `test.xml`.

`bazel coverage` reports line, branch, and method coverage of instrumented C# sources, collected with
[Coverlet](https://github.com/coverlet-coverage/coverlet) and merged by Bazel into LCOV. That's the code a
test depends on, in both modes. Add `--instrument_test_targets` to count the test's own sources too. NuGet
packages and the test frameworks are never instrumented, so their pdbs don't slow coverage down. CI
checks coverage on Linux, macOS and Windows. On Windows it needs Bazel 9 or later, since older Bazel can't start its
coverage wrapper there.
""",
    implementation = _csharp_test_impl,
    attrs = _TEST_ATTRS,
    cfg = target_framework_transition,
    executable = True,
    test = True,
    toolchains = [CSHARP_TOOLCHAIN],
)


