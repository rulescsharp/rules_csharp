"""Collects the csharp_ide description files of some targets, and the files they compile with, as runfiles."""

load("//csharp:defs.bzl", "CSharpAnalyzerInfo", "CSharpInfo", "csharp_common")
load("//csharp:ide.bzl", "csharp_ide")

_CompileInputsInfo = provider(
    doc = "Sources, reference assemblies and analyzers of a target and its dependencies.",
    fields = {"files": "Depset of Files."},
)

def _compile_inputs_impl(target, ctx):
    attr = ctx.rule.attr
    deps = list(getattr(attr, "deps", [])) + list(getattr(attr, "exports", [])) + list(getattr(attr, "plugins", []))
    transitive = [d[_CompileInputsInfo].files for d in deps if _CompileInputsInfo in d]
    if CSharpInfo in target:
        transitive.append(target[CSharpInfo].transitive_compile_refs)
        compilation = target[CSharpInfo].compilation
        if compilation:
            transitive.append(depset(compilation.generated_sources + compilation.references + [r.file for r in compilation.resources] + compilation.additional_files + compilation.editorconfig_files))
    if CSharpAnalyzerInfo in target:
        transitive.append(target[CSharpAnalyzerInfo].analyzers)
    return [_CompileInputsInfo(files = depset(getattr(ctx.rule.files, "srcs", []), transitive = transitive))]

_compile_inputs = aspect(
    implementation = _compile_inputs_impl,
    attr_aspects = ["deps", "exports", "plugins"],
)

# ide_project_test builds the generated projects with the 10.0.116 SDK, which bundles only the net10.0 targeting
# pack, so the descriptions are for net10.0 whatever the newest framework of the root module is.
_TFM_FLAG = str(Label("//csharp/settings:target_framework"))

def _net10_impl(_settings, _attr):
    return {_TFM_FLAG: "net10.0"}

_net10 = transition(
    implementation = _net10_impl,
    inputs = [],
    outputs = [_TFM_FLAG],
)

def _ide_descriptions_impl(ctx):
    files = depset(transitive = [d[OutputGroupInfo].csharp_ide for d in ctx.attr.deps])
    inputs = depset(transitive = [d[_CompileInputsInfo].files for d in ctx.attr.deps])
    return [DefaultInfo(files = files, runfiles = ctx.runfiles(transitive_files = depset(transitive = [files, inputs])))]

ide_descriptions = rule(
    implementation = _ide_descriptions_impl,
    attrs = {
        "deps": attr.label_list(aspects = [csharp_ide, _compile_inputs], cfg = _net10),
    },
)

def _ide_descriptions_by_configuration_impl(ctx):
    # The same target described in two configurations has one short path, so each copy goes under its own directory.
    descriptions = [
        f
        for d in ctx.attr.deps
        for f in d[OutputGroupInfo].csharp_ide.to_list()
        if f.basename.endswith(".csharp_ide.json")
    ]
    copies = []
    for i, f in enumerate(sorted({f: None for f in descriptions}.keys(), key = lambda f: f.path)):
        copy = ctx.actions.declare_file("{}/{}/{}".format(ctx.label.name, i, f.short_path))
        ctx.actions.symlink(output = copy, target_file = f)
        copies.append(copy)
    return [DefaultInfo(files = depset(copies), runfiles = ctx.runfiles(files = copies))]

# Unlike ide_descriptions, this keeps each target in the configuration its dependents give it.
ide_descriptions_by_configuration = rule(
    implementation = _ide_descriptions_by_configuration_impl,
    doc = "Collects the csharp_ide description files of some targets as <name>/<index>/<short path>, one index per file.",
    attrs = {
        "deps": attr.label_list(aspects = [csharp_ide]),
    },
)

def _directory_library_impl(ctx):
    srcs = ctx.actions.declare_directory(ctx.label.name + "_srcs")
    ctx.actions.run(
        executable = ctx.executable._write_directory,
        arguments = [srcs.path] + [f.path for f in ctx.files.srcs],
        inputs = ctx.files.srcs,
        outputs = [srcs],
    )
    return csharp_common.compile(ctx, srcs = [srcs])

directory_library = rule(
    implementation = _directory_library_impl,
    doc = "A C# library compiled from a directory that holds copies of srcs.",
    attrs = dict(
        csharp_common.attrs,
        srcs = attr.label_list(allow_files = [".cs"]),
        _write_directory = attr.label(default = "//tests/integration:write_directory", executable = True, cfg = "exec"),
    ),
    toolchains = csharp_common.toolchains,
)
