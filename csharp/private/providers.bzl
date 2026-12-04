"""Providers for compilation, tooling, and runtime artifacts."""

CSharpInfo = provider(
    doc = "Propagates compilation references, runtime assemblies, and unmanaged libraries.",
    fields = {
        "compile_ref": "Metadata-only reference assembly File produced by -refout.",
        "friend_refs": "Depset of structs with `public` and `internal` reference assembly Files and the `friends` assembly names of each library with `internals_visible_to`. A friend compiles against `internal`, every other dependent against `public`. Providers created before this field existed lack it, so read it with getattr.",
        "framework_references": "Depset of shared framework names (for example Microsoft.AspNetCore.App) this target and its dependencies need at compile time and run time. Providers created before this field existed lack it, so read it with getattr.",
        "interceptors_namespaces": "Depset of namespace strings that NuGet packages among the direct dependencies, and the imports they pull in, enable interceptors in, the way their MSBuild targets add to InterceptorsNamespaces. Compiling dependents pass them to csc. Providers created before this field existed lack it, so read it with getattr.",
        "pdb": "Portable program database symbol File.",
        "runtime_dll": "Implementation assembly File.",
        "target_framework": "Target framework moniker string (for example net8.0).",
        "transitive_assemblies": "Preorder depset of structs with the `target_framework`, `runtime_dll`, `pdb` and `compile_refs` of each library built from source here and in its dependencies, so a dependent keeps one copy of a library built for two frameworks. Providers created before this field existed lack it, so read it with getattr.",
        "transitive_compile_refs": "Depset of reference assembly Files for compilation.",
        "transitive_content": "Depset of structs with a `path` in the app directory, the `file` that lands there and the `dll` of the library built from sources that brought it, else None, from the `content` and `copy_to_output` of this target and its dependencies. Providers created before this field existed lack it, so read it with getattr.",
        "transitive_native_libs": "Depset of target platform unmanaged shared libraries.",
        "transitive_pdbs": "Depset of the pdb Files of this target and the assemblies it depends on that were built from sources. Providers created before this field existed lack it, so read it with getattr.",
        "transitive_runtime_dlls": "Depset of runtime assembly Files for execution.",
        "transitive_satellites": "Depset of satellite resource assembly Files, each in a directory named after its culture, such as `fr/Name.resources.dll`. Providers created before this field existed lack it, so read it with getattr.",
        "transitive_test_runtime_dlls": "Depset of Files that a library csharp_test stages next to the test assembly, such as VSTest adapters. Optional, treated as empty when unset.",
        "xml_doc": "XML documentation File written with `generate_documentation_file`, or None. Providers created before this field existed lack it, so read it with getattr.",
    },
)

CSharpAnalyzerInfo = provider(
    doc = "Propagates Roslyn analyzer and source generator assembly files.",
    fields = {
        "analyzers": "Depset of Roslyn analyzer and generator assembly Files, plus the AnalysisLevel `.globalconfig` Files of the Microsoft.CodeAnalysis.NetAnalyzers package.",
    },
)

CSharpToolchainInfo = provider(
    doc = "Defines resolved C# SDK tools, packs, and target monikers.",
    fields = {
        "aspnetcore_ref_pack": "Depset of reference assembly Files for Microsoft.AspNetCore.App.",
        "aspnetcore_ref_pack_analyzers": "Depset of source generator and analyzer Files from the Microsoft.AspNetCore.App targeting pack.",
        "csc_dll": "Host File for Roslyn compiler assembly.",
        "csc_worker": "CscWorker.dll File, which dotnet_muxer runs as the persistent compile worker.",
        "csc_worker_files": "Depset of the dotnet runtime and compiler files that compiles run with, CscWorker included.",
        "dotnet_env": "Dictionary of sealed environment variables for hermetic dotnet execution.",
        "dotnet_muxer": "Host executable File for dotnet driver.",
        "dotnet_runtime_files": "Depset of the dotnet driver and the runtime files it needs to run an app.",
        "host_pack": "Binary template File for target platform application host.",
        "host_rid": "Host runtime identifier string.",
        "analysis_level_configs": "Dictionary from file name to the SDK's analysislevel_<N>_default.globalconfig Files.",
        "net_analyzers": "Depset of the SDK's CA analyzer Files that compiles pass by default, like dotnet build.",
        "ref_pack": "Depset of reference assembly Files for target framework.",
        "ref_pack_analyzers": "Depset of source generator and analyzer Files from the target framework's targeting pack.",
        "runtime_muxer": "The target platform's dotnet File, which the app's runtime directory carries.",
        "runtime_pack": "Depset of runtime assembly Files for target platform.",
        "supports_path_mapping": "Whether compiles let Bazel map their paths under --experimental_output_paths=strip. Providers created before this field existed lack it, so read it with getattr.",
        "target_framework": "Target framework moniker string.",
        "target_rid": "Target runtime identifier string.",
        "vstest_dll": "Host File for vstest.console.dll.",
        "vstest_files": "Depset of the files vstest.console.dll loads from its directory.",
    },
)
