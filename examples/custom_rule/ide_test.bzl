"""A test that the csharp_ide aspect describes a rule built on csharp_common.compile."""

load("@rules_csharp//csharp:ide.bzl", "CSharpIdeInfo", "csharp_ide")

def _greeting_ide_test_impl(ctx):
    target = ctx.attr.target
    project = target[CSharpIdeInfo].project
    if project == None:
        fail("{} has no IDE project".format(target.label))
    got = {
        "generated_sources": [p.rpartition("/")[2] for p in project.generated_sources],
        "implicit_usings": project.implicit_usings,
        "kind": project.kind,
        "label": project.label,
        "langversion": project.langversion,
        "nullable": project.nullable,
        "output_assembly": project.output_assembly,
        "output_type": project.output_type,
        "sdk": project.sdk,
        "sources": project.sources,
        "warning_level": project.warning_level,
    }
    want = {
        "generated_sources": ["greeting.cs", "greeting.AssemblyInfo.g.cs"],
        "implicit_usings": True,
        "kind": "greeting_library",
        "label": "//custom_rule:greeting",
        "langversion": "",
        "nullable": "enable",
        "output_assembly": "greeting",
        "output_type": "Library",
        "sdk": "Microsoft.NET.Sdk",
        "sources": [],
        "warning_level": -1,
    }
    if got != want:
        fail("IDE project of {} is {}, want {}".format(target.label, got, want))
    if "greeting.csharp_ide.json" not in [f.basename for f in target[OutputGroupInfo].csharp_ide.to_list()]:
        fail("{} writes no greeting.csharp_ide.json".format(target.label))

    is_windows = ctx.target_platform_has_constraint(ctx.attr._windows[platform_common.ConstraintValueInfo])
    script = ctx.actions.declare_file(ctx.label.name + (".bat" if is_windows else ".sh"))
    ctx.actions.write(script, "@exit /b 0\r\n" if is_windows else "#!/bin/sh\nexit 0\n", is_executable = True)
    return [DefaultInfo(executable = script)]

greeting_ide_test = rule(
    implementation = _greeting_ide_test_impl,
    attrs = {
        "target": attr.label(aspects = [csharp_ide], mandatory = True),
        "_windows": attr.label(default = "@platforms//os:windows"),
    },
    test = True,
)
