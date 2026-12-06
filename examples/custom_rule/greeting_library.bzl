"""A rule that generates a C# class and compiles it with csharp_common."""

load("@rules_csharp//csharp:defs.bzl", "CSharpInfo", "csharp_common")

def _greeting_library_impl(ctx):
    src = ctx.actions.declare_file(ctx.label.name + ".cs")
    ctx.actions.write(src, """namespace RulesCsharp.Examples;

public static class Greeting
{{
    public static string Text => "{}";
}}
""".format(ctx.attr.greeting))
    return csharp_common.compile(ctx, srcs = [src], deps = ctx.attr.deps)

greeting_library = rule(
    implementation = _greeting_library_impl,
    attrs = dict(
        csharp_common.attrs,
        deps = attr.label_list(providers = [CSharpInfo]),
        greeting = attr.string(mandatory = True),
    ),
    toolchains = csharp_common.toolchains,
)
