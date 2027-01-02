"""An aspect that describes each C# target the way an IDE project needs it."""

load(":providers.bzl", "CSharpInfo")

CSharpIdeInfo = provider(
    doc = "The project description of one C# target and the description files of it and its C# dependencies.",
    fields = {
        "project": "Struct with the fields written to this target's description file.",
        "files": "Depset of the description files of this target and its C# dependencies.",
        "inputs": "Depset of the generated sources, references and analyzers that the description files of this target and its C# dependencies name, so building the output group makes them exist for the IDE.",
    },
)

def _paths(files):
    return [f.path for f in files]

def _project_label(label):
    # Main repository labels print as @@//pkg:name under Bzlmod, so write them the way users do.
    return "//{}:{}".format(label.package, label.name)

def _csharp_ide_impl(target, ctx):
    deps = list(getattr(ctx.rule.attr, "deps", [])) + list(getattr(ctx.rule.attr, "exports", []))
    transitive = [d[CSharpIdeInfo].files for d in deps if CSharpIdeInfo in d]
    transitive_inputs = [d[CSharpIdeInfo].inputs for d in deps if CSharpIdeInfo in d]
    compilation = target[CSharpInfo].compilation if CSharpInfo in target else None
    if compilation == None:
        return [
            CSharpIdeInfo(
                project = None,
                files = depset(transitive = transitive),
                inputs = depset(transitive = transitive_inputs),
            ),
            OutputGroupInfo(csharp_ide = depset(transitive = transitive + transitive_inputs)),
        ]

    info = target[CSharpInfo]

    # Main repository dependencies are referenced through their Bazel reference assemblies, like external
    # ones. Each generated project reports its own reference assembly as TargetRefPath, so the IDE turns
    # those references back into project references and navigation lands in their sources.
    is_main_repo = target.label.repo_name == ""
    reference_files = compilation.references
    resource_files = [r.file for r in compilation.resources]
    project = struct(
        label = _project_label(target.label) if is_main_repo else str(target.label),
        package = target.label.package,
        name = target.label.name,
        kind = ctx.rule.kind,
        output_type = compilation.output_type,
        output_assembly = compilation.output_assembly,
        sdk = compilation.sdk,
        target_framework = info.target_framework,
        sources = _paths(compilation.sources),
        # A directory, such as the output of a code generator, compiles the .cs files it holds.
        generated_sources = [f.path + "/**/*.cs" if f.is_directory else f.path for f in compilation.generated_sources],
        # Each with the path in its owner's package that Bazel compiles it as, which sets its namespace.
        razor_sources = [struct(path = f.path, target_path = p) for f, p in zip(compilation.razor_sources, compilation.razor_target_paths)],
        resources = [struct(path = r.file.path, logical_name = r.logical_name) for r in compilation.resources],
        additional_files = _paths(compilation.additional_files),
        editorconfig_files = _paths(compilation.editorconfig_files),
        defines = compilation.defines,
        langversion = compilation.langversion,
        allow_unsafe_blocks = compilation.allow_unsafe_blocks,
        enable_request_delegate_generator = compilation.enable_request_delegate_generator,
        enable_configuration_binding_generator = compilation.enable_configuration_binding_generator,
        enforce_code_style_in_build = compilation.enforce_code_style_in_build,
        generate_assembly_info = compilation.generate_assembly_info,
        version = compilation.version,
        implicit_usings = compilation.implicit_usings,
        usings = compilation.usings,
        nullable = compilation.nullable,
        warning_level = compilation.warning_level,
        warn_as_error = compilation.warn_as_error,
        nowarn = compilation.nowarn,
        framework_references = compilation.framework_references,
        runtime_config_options = compilation.runtime_config_options,
        ref_assembly = info.compile_ref.path,
        references = _paths(reference_files),
        reference_aliases = {f.path: aliases for f, aliases in compilation.reference_aliases.items()},
        analyzers = _paths(compilation.analyzers),
    )
    out = ctx.actions.declare_file(target.label.name + ".csharp_ide.json")
    ctx.actions.write(out, json.encode_indent(project) + "\n")
    files = depset([out], transitive = transitive)

    # The generated project points at these files under the execution root, and Bazel creates them only
    # when the output group asks for them.
    inputs = depset(compilation.generated_sources + [f for f in compilation.razor_sources if not f.is_source] + [f for f in resource_files if not f.is_source] + [f for f in compilation.additional_files if not f.is_source] + [f for f in compilation.editorconfig_files if not f.is_source] + reference_files + compilation.analyzers + [info.compile_ref], transitive = transitive_inputs)
    return [
        CSharpIdeInfo(project = project, files = files, inputs = inputs),
        OutputGroupInfo(csharp_ide = depset(transitive = [files, inputs])),
    ]

csharp_ide = aspect(
    implementation = _csharp_ide_impl,
    attr_aspects = ["deps", "exports"],
    doc = """Writes `<name>.csharp_ide.json` for each C# target in the build graph.

Each file names the sources, generated sources, Razor sources, resources, target framework, defines, langversion,
nullable context, warning settings, references and analyzers that the target compiles with and the runtime config
options of a binary or test, so a generator can write IDE project files that agree with the Bazel build. Request the
files with `--aspects=@rules_csharp//csharp:ide.bzl%csharp_ide --output_groups=+csharp_ide`.
""",
)
