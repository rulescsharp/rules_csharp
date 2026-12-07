"""An aspect that describes each C# target the way an IDE project needs it."""

load(":compile.bzl", "framework_references", "output_assembly")
load(":providers.bzl", "CSharpAnalyzerInfo", "CSharpInfo")

CSharpIdeInfo = provider(
    doc = "The project description of one C# target and the description files of it and its C# dependencies.",
    fields = {
        "project": "Struct with the fields written to this target's description file.",
        "files": "Depset of the description files of this target and its C# dependencies.",
        "inputs": "Depset of the generated sources, references and analyzers that the description files of this target and its C# dependencies name, so building the output group makes them exist for the IDE.",
    },
)

_SOURCE_RULES = [
    "csharp_analyzer_library",
    "csharp_binary",
    "csharp_library",
    "csharp_test",
]

def _paths(files):
    return [f.path for f in files]

def _project_label(label):
    # Main repository labels print as @@//pkg:name under Bzlmod, so write them the way users do.
    return "//{}:{}".format(label.package, label.name)

def _csharp_ide_impl(target, ctx):
    deps = list(getattr(ctx.rule.attr, "deps", [])) + list(getattr(ctx.rule.attr, "exports", []))
    transitive = [d[CSharpIdeInfo].files for d in deps if CSharpIdeInfo in d]
    transitive_inputs = [d[CSharpIdeInfo].inputs for d in deps if CSharpIdeInfo in d]
    if ctx.rule.kind not in _SOURCE_RULES or CSharpInfo not in target:
        return [
            CSharpIdeInfo(
                project = None,
                files = depset(transitive = transitive),
                inputs = depset(transitive = transitive_inputs),
            ),
            OutputGroupInfo(csharp_ide = depset(transitive = transitive + transitive_inputs)),
        ]

    info = target[CSharpInfo]
    attr = ctx.rule.attr

    # The compile helpers read only attr and label.
    rule_ctx = struct(attr = attr, label = target.label)
    is_exe = ctx.rule.kind == "csharp_binary" or (
        ctx.rule.kind == "csharp_test" and getattr(attr, "target_type", "exe") == "exe"
    )

    # Main repository dependencies are referenced through their Bazel reference assemblies, like external
    # ones. Each generated project reports its own reference assembly as TargetRefPath, so the IDE turns
    # those references back into project references and navigation lands in their sources.
    is_main_repo = target.label.workspace_name == ""
    reference_files = [ref for ref in info.transitive_compile_refs.to_list() if ref != info.compile_ref]
    references = _paths(reference_files)

    analyzer_files = []
    for plugin in list(getattr(attr, "plugins", [])) + deps:
        if CSharpAnalyzerInfo in plugin:
            analyzer_files.extend(plugin[CSharpAnalyzerInfo].analyzers.to_list())
    analyzers = _paths(analyzer_files)

    srcs = getattr(ctx.rule.files, "srcs", [])
    generated_sources = [f for f in srcs if not f.is_source]
    project = struct(
        label = _project_label(target.label) if is_main_repo else str(target.label),
        package = target.label.package,
        name = target.label.name,
        kind = ctx.rule.kind,
        output_type = "Exe" if is_exe else "Library",
        output_assembly = output_assembly(rule_ctx),
        sdk = getattr(attr, "sdk", "Microsoft.NET.Sdk"),
        target_framework = info.target_framework,
        sources = [f.path for f in srcs if f.is_source],
        generated_sources = _paths(generated_sources),
        defines = list(getattr(attr, "defines", [])),
        langversion = getattr(attr, "langversion", ""),
        allow_unsafe_blocks = getattr(attr, "allow_unsafe_blocks", False),
        implicit_usings = getattr(attr, "implicit_usings", True),
        usings = list(getattr(attr, "usings", [])),
        # compile.bzl always passes -nullable:enable.
        nullable = "enable",
        warning_level = getattr(attr, "warning_level", -1),
        warn_as_error = getattr(attr, "warn_as_error", False),
        nowarn = list(getattr(attr, "nowarn", [])),
        framework_references = framework_references(rule_ctx, deps).to_list(),
        ref_assembly = info.compile_ref.path,
        references = references,
        analyzers = analyzers,
    )
    out = ctx.actions.declare_file(target.label.name + ".csharp_ide.json")
    ctx.actions.write(out, json.encode_indent(project) + "\n")
    files = depset([out], transitive = transitive)

    # The generated project points at these files under the execution root, and Bazel creates them only
    # when the output group asks for them.
    inputs = depset(generated_sources + reference_files + analyzer_files + [info.compile_ref], transitive = transitive_inputs)
    return [
        CSharpIdeInfo(project = project, files = files, inputs = inputs),
        OutputGroupInfo(csharp_ide = depset(transitive = [files, inputs])),
    ]

csharp_ide = aspect(
    implementation = _csharp_ide_impl,
    attr_aspects = ["deps", "exports"],
    doc = """Writes `<name>.csharp_ide.json` for each C# target in the build graph.

Each file names the sources, generated sources, target framework, defines, langversion,
nullable context, warning settings, references and analyzers that the target compiles with, so a generator
can write IDE project files that agree with the Bazel build. Request the files with
`--aspects=@rules_csharp//csharp:ide.bzl%csharp_ide --output_groups=+csharp_ide`.
""",
)
