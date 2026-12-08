"""Compile API for rules that build C# assemblies, like cc_common for C++.

A custom rule calls `csharp_common.compile` to get the same compile action and CSharpInfo as
csharp_library:

```starlark
load("@rules_csharp//csharp:defs.bzl", "CSharpInfo", "csharp_common")

def _impl(ctx):
    return csharp_common.compile(ctx, srcs = ctx.files.srcs, deps = ctx.attr.deps)

my_library = rule(
    implementation = _impl,
    attrs = dict(
        csharp_common.attrs,
        srcs = attr.label_list(allow_files = [".cs"]),
        deps = attr.label_list(providers = [CSharpInfo]),
    ),
    toolchains = csharp_common.toolchains,
)
```

A rule that should take the same attributes as csharp_library uses `csharp_common.library_attrs`
instead of `csharp_common.attrs`, and `cfg = csharp_common.target_framework_transition` so its
`target_framework` attribute picks the framework of its deps the way csharp_library's does.
The `library_attrs` set can grow in a minor release when csharp_library gains an attribute, so
a rule that adds its own attributes on top of it should pick names csharp_library is unlikely to use.
"""

load("//csharp/private:common.bzl", "CSHARP_TOOLCHAIN", "TARGET_FRAMEWORK_FLAG_ATTR", "target_framework_transition")
load("//csharp/private:compile.bzl", "COMMON_ATTRS", _compile = "compile")

csharp_common = struct(
    attrs = {"_target_framework_flag": TARGET_FRAMEWORK_FLAG_ATTR},
    compile = _compile,
    library_attrs = COMMON_ATTRS,
    target_framework_transition = target_framework_transition,
    toolchains = [CSHARP_TOOLCHAIN],
)
