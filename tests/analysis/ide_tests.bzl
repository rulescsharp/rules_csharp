"""Analysis tests for the csharp_ide aspect."""

load("@bazel_skylib//lib:unittest.bzl", "analysistest", "asserts")
load("//csharp:defs.bzl", "CSharpAnalyzerInfo", "CSharpInfo")
load("//csharp:ide.bzl", "CSharpIdeInfo", "csharp_ide")

def _ide_project_test_impl(ctx):
    env = analysistest.begin(ctx)
    target = analysistest.target_under_test(env)
    project = target[CSharpIdeInfo].project
    asserts.true(env, project != None, "Expected a project for %s" % target.label)
    if project == None:
        return analysistest.end(env)

    asserts.equals(env, ctx.attr.output_type, project.output_type)
    if ctx.attr.target_framework:
        asserts.equals(env, ctx.attr.target_framework, project.target_framework)
    else:
        # The default follows the newest configured SDK.
        asserts.true(env, project.target_framework.startswith("net"), "Expected a TFM, got %s" % project.target_framework)
    asserts.equals(env, ctx.attr.sdk, project.sdk)
    basenames = [p.split("/")[-1] for p in project.sources]
    asserts.equals(env, sorted(ctx.attr.sources), sorted(basenames))
    asserts.equals(env, "//{}:{}".format(target.label.package, target.label.name), project.label)
    for name in ctx.attr.framework_references:
        asserts.true(env, name in project.framework_references, "Expected %s in %s" % (name, project.framework_references))
    ref_basenames = [p.split("/")[-1] for p in project.references]
    for name in ctx.attr.references:
        asserts.true(env, name in ref_basenames, "Expected %s in references, got %s" % (name, ref_basenames))

    for name in ctx.attr.not_references:
        asserts.false(env, name in ref_basenames, "Expected no %s in references, got %s" % (name, ref_basenames))

    # The description file of every C# dependency is in the output group too.
    file_names = [f.basename for f in target[OutputGroupInfo].csharp_ide.to_list()]

    # The project reports its own reference assembly, which the output group builds, so references to it
    # from other projects match this project. It never references itself.
    asserts.true(env, project.ref_assembly in [f.path for f in target[OutputGroupInfo].csharp_ide.to_list()], "Expected %s in csharp_ide" % project.ref_assembly)
    asserts.false(env, project.ref_assembly in project.references, "Expected no %s in references" % project.ref_assembly)
    for name in ctx.attr.description_files:
        asserts.true(env, name in file_names, "Expected %s in csharp_ide, got %s" % (name, file_names))

    # So are the generated sources the project compiles, which only exist once Bazel builds them.
    for name in ctx.attr.generated_sources:
        asserts.true(env, name in [p.split("/")[-1] for p in project.generated_sources], "Expected %s in generated_sources, got %s" % (name, project.generated_sources))
        asserts.true(env, name in file_names, "Expected %s in csharp_ide, got %s" % (name, file_names))
    return analysistest.end(env)

ide_project_test = analysistest.make(
    _ide_project_test_impl,
    extra_target_under_test_aspects = [csharp_ide],
    attrs = {
        "description_files": attr.string_list(),
        "framework_references": attr.string_list(),
        "generated_sources": attr.string_list(),
        "not_references": attr.string_list(),
        "output_type": attr.string(mandatory = True),
        "references": attr.string_list(),
        "sdk": attr.string(default = "Microsoft.NET.Sdk"),
        "sources": attr.string_list(mandatory = True),
        "target_framework": attr.string(),
    },
)

def _ide_skipped_test_impl(ctx):
    env = analysistest.begin(ctx)
    target = analysistest.target_under_test(env)
    asserts.equals(env, None, target[CSharpIdeInfo].project)
    return analysistest.end(env)

ide_skipped_test = analysistest.make(
    _ide_skipped_test_impl,
    extra_target_under_test_aspects = [csharp_ide],
)

def _minimal_csharp_info_impl(ctx):
    ref = ctx.actions.declare_file(ctx.label.name + ".ref.dll")
    dll = ctx.actions.declare_file(ctx.label.name + ".dll")
    ctx.actions.write(ref, "")
    ctx.actions.write(dll, "")
    return [CSharpInfo(compile_ref = ref, runtime_dll = dll), CSharpAnalyzerInfo()]

# Providers built with only the fields a rule outside this module is sure to set.
minimal_csharp_info = rule(implementation = _minimal_csharp_info_impl)
