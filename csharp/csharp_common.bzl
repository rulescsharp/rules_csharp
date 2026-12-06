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
"""

load("//csharp/private:common.bzl", "CSHARP_TOOLCHAIN", "TARGET_FRAMEWORK_FLAG_ATTR")
load("//csharp/private:compile.bzl", _compile = "compile")

csharp_common = struct(
    attrs = {"_target_framework_flag": TARGET_FRAMEWORK_FLAG_ATTR},
    compile = _compile,
    toolchains = [CSHARP_TOOLCHAIN],
)
