"""Protobuf and gRPC rules for rules_csharp.

These rules live in the `rules_csharp_proto` module so the core `rules_csharp` module carries no
protobuf dependency. Add both modules to `MODULE.bazel`:

```starlark
bazel_dep(name = "rules_csharp", version = "0.13.0")
bazel_dep(name = "rules_csharp_proto", version = "0.13.0")
```

Then load the rules from this file:

```starlark
load("@rules_csharp_proto//csharp:defs.bzl", "csharp_grpc_library", "csharp_proto_library")
```

Each `csharp_proto_library` compiles the `.proto` files of one `proto_library`. When `order.proto`
imports `money.proto` from another `proto_library`, give that one its own `csharp_proto_library`
and put it in `deps` or `exports`, directly or through a `csharp_library` that exports it.
Protos whose C# ships in a NuGet package other than `Google.Protobuf` need their own
`csharp_proto_library` too. The generated code also needs the `Google.Protobuf` package, which has
the well-known types such as `google.protobuf.Timestamp`:

```starlark
csharp_proto_library(
    name = "money_cs_proto",
    proto = ":money_proto",
    deps = ["@nuget//:Google.Protobuf"],
)

csharp_proto_library(
    name = "order_cs_proto",
    proto = ":order_proto",  # imports money.proto and google/protobuf/timestamp.proto
    deps = [
        ":money_cs_proto",
        "@nuget//:Google.Protobuf",
    ],
)
```

The rules run protoc from protobuf's proto toolchain. By default that's protoc built from source,
which needs a C++17 compiler. To use the prebuilt protoc that protobuf publishes, add this to
`.bazelrc`:

```
common --@protobuf//bazel/toolchains:prefer_prebuilt_protoc
```

protobuf publishes no Windows Arm64 protoc, so there the rules run the x64 one with or without that
flag.

On Bazel 7 and 8 also add `common --incompatible_enable_proto_toolchain_resolution`, or
`proto_library` keeps building protoc from source. Bazel 7's default C++ toolchain can't build it.
Under `--incompatible_auto_exec_groups`, every `proto_library` fails analysis while proto
toolchain resolution is on, the default since Bazel 9. protobuf's protoc authenticity check runs
an action without passing its toolchain. The fix, https://github.com/protocolbuffers/protobuf/pull/28328,
isn't in a stable protobuf release yet. Until it is, add
`common --noincompatible_enable_proto_toolchain_resolution` next to `--incompatible_auto_exec_groups`.
`proto_library` then builds protoc from source.

`csharp_grpc_library` runs `grpc_csharp_plugin` from the `Grpc.Tools` NuGet package, which Bazel
downloads from nuget.org when a build first needs it. The `grpc` extension's `tools` tag sets where
it comes from, with the same attributes and meaning as on `csharp.toolchain`:

```starlark
grpc = use_extension("@rules_csharp_proto//csharp:extensions.bzl", "grpc")
grpc.tools(
    mirror_urls = ["https://artifacts.example.com/nuget"],
    use_public_sources = False,
)
```

| Attribute | Description |
| :--- | :--- |
| `mirror_urls` | Mirror base URLs, tried in order. Each serves `grpc.tools.<version>.nupkg` at its root or as a NuGet flat container, `grpc.tools/<version>/grpc.tools.<version>.nupkg`. |
| `use_public_sources` | Whether to fall back to nuget.org after the mirrors. Defaults to `True`. When `False`, Bazel never contacts nuget.org for it, and with no mirror the build fails and says how to provide the plugin. Once any tag turns it off, other tags can't turn it back on. |
| `netrc` | Authentication netrc configuration file label. Without it, `$NETRC` or the user's `.netrc` is read. |
| `auth_patterns` | Host to authentication pattern mappings. |

For an offline build, set these on `grpc.tools` too. Grpc.Tools takes its own `mirror_urls`,
`use_public_sources` and `netrc` here, so turning public sources off on `csharp.toolchain` and
`nuget` alone doesn't keep Bazel off nuget.org for it.

The root module's tags win over those of its dependencies. A build that registers its own
`proto_lang_toolchain` for `@rules_csharp_proto//csharp/toolchains:grpc_toolchain_type`, for example
with the plugin from its own NuGet hub, never downloads it.
"""

load("@protobuf//bazel/common:proto_info.bzl", "ProtoInfo")
load("@rules_csharp//csharp:defs.bzl", "CSharpInfo", "csharp_common")
load("//csharp/private:aspects.bzl", "CSharpGrpcGenInfo", "CSharpProtoGenInfo", "CSharpProtoSourcesAspectInfo", "CSharpProtoSourcesInfo", "GRPC_TOOLCHAIN", "csharp_grpc_aspect", "csharp_proto_aspect", "csharp_proto_sources_aspect", "grpc_generate", "lang_toolchain")

_PROTOBUF_REPO = Label("@protobuf//:BUILD").repo_name

def _label(label):
    return str(label) if label.repo_name else "//{}:{}".format(label.package, label.name)

def _proto_common_impl(ctx, is_grpc = False):
    proto_info = ctx.attr.proto[ProtoInfo]

    # protoc writes C# only for direct_sources, so every other proto this one imports has to come
    # from a csharp_proto_library in deps or exports. The protobuf module's own protos ship in
    # Google.Protobuf. Paths are compared by short_path because a dep on another target_framework
    # sees the same proto under another output root.
    covered = depset(direct = proto_info.direct_sources, transitive = [
        d[CSharpProtoSourcesAspectInfo].sources
        for d in ctx.attr.deps + ctx.attr.exports
        if CSharpProtoSourcesAspectInfo in d
    ])
    covered_set = {f.short_path: None for f in covered.to_list()}
    missing = [
        f
        for f in proto_info.transitive_sources.to_list()
        if f.short_path not in covered_set and f.owner.repo_name != _PROTOBUF_REPO
    ]
    if missing:
        fail(("proto imports .proto files that no csharp_proto_library in deps or exports " +
              "compiles:\n  {}\nAdd a csharp_proto_library for each proto_library that has them " +
              "to deps or exports.").format(
            "\n  ".join([_label(f.owner) for f in missing]),
        ))

    generated_cs = list(ctx.attr.proto[CSharpProtoGenInfo].srcs)
    if not generated_cs:
        fail("No proto sources found in ProtoInfo provider")

    if is_grpc:
        if ctx.attr.plugin:
            # A plugin set on the target replaces the one from the gRPC toolchain.
            info = lang_toolchain(ctx, GRPC_TOOLCHAIN)
            info = struct(
                out_replacement_format_flag = info.out_replacement_format_flag,
                output_files = getattr(info, "output_files", "legacy"),
                plugin = ctx.attr.plugin[DefaultInfo].files_to_run,
                plugin_format_flag = info.plugin_format_flag,
                proto_compiler = info.proto_compiler,
                protoc_opts = info.protoc_opts,
                mnemonic = info.mnemonic,
                progress_message = info.progress_message,
                toolchain_type = getattr(info, "toolchain_type", None),
            )
            generated_cs.append(grpc_generate(ctx, ctx.label.name + "_grpc", proto_info, info))
        else:
            generated_cs += ctx.attr.proto[CSharpGrpcGenInfo].srcs

    return csharp_common.compile(
        ctx,
        srcs = ctx.files.srcs + generated_cs,
        deps = ctx.attr.deps,
        exports = ctx.attr.exports,
        target_framework = ctx.attr.target_framework,
    ) + [CSharpProtoSourcesInfo(sources = covered)]

def _csharp_proto_library_impl(ctx):
    return _proto_common_impl(ctx, is_grpc = False)

def _csharp_grpc_library_impl(ctx):
    return _proto_common_impl(ctx, is_grpc = True)

_PROTO_DOC = ("The `proto_library` whose `.proto` files this target compiles to C#. Protos it " +
              "imports from other `proto_library` targets aren't compiled here. Put a " +
              "`csharp_proto_library` for each of those in `deps` or `exports`, the same " +
              "as a `ProjectReference` to the project that compiles them, directly or through a " +
              "`csharp_library` that exports it. Analysis fails and names the missing protos otherwise. The well-known types such as `google/protobuf/timestamp.proto` come " +
              "from the `Google.Protobuf` package.")

def _with_sources_aspect(attrs):
    # Follow deps and exports through csharp_library targets that re-export a csharp_proto_library.
    attrs = dict(attrs)
    for name in ("deps", "exports"):
        attrs[name] = attr.label_list(
            default = [],
            doc = "Direct dependency libraries." if name == "deps" else "Dependencies exported to downstream consumers.",
            providers = [[CSharpInfo]],
            aspects = [csharp_proto_sources_aspect],
        )
    return attrs

_PROTO_ATTRS = _with_sources_aspect(csharp_common.library_attrs)
_PROTO_ATTRS.update({
    "srcs": attr.label_list(
        allow_files = [".cs"],
        default = [],
        doc = "C# source files to compile.",
    ),
    "proto": attr.label(
        mandatory = True,
        providers = [ProtoInfo],
        aspects = [csharp_proto_aspect],
        doc = _PROTO_DOC,
    ),
})

_GRPC_ATTRS = dict(_PROTO_ATTRS)
_GRPC_ATTRS["proto"] = attr.label(
    mandatory = True,
    providers = [ProtoInfo],
    aspects = [csharp_proto_aspect, csharp_grpc_aspect],
    doc = _PROTO_DOC,
)
_GRPC_ATTRS.update({
    "plugin": attr.label(
        executable = True,
        cfg = "exec",
        allow_single_file = True,
        doc = "A protoc plugin that writes the gRPC client and service code, instead of the one from " +
              "the `@rules_csharp_proto//csharp/toolchains:grpc_toolchain_type` toolchain. That " +
              "toolchain's default is `grpc_csharp_plugin` from the `Grpc.Tools` 2.85.0 NuGet package, " +
              "picked for the exec platform (Linux x64, arm64 and x86, macOS, Windows x64, x86 and Arm64). " +
              "Register another `proto_lang_toolchain` for that type, or set this, to use another build " +
              "of the plugin, for example one built from source with the `grpc` module.",
    ),
})

csharp_proto_library = rule(
    doc = "Compiles Protocol Buffer definitions into a C# assembly library.",
    implementation = _csharp_proto_library_impl,
    attrs = _PROTO_ATTRS,
    cfg = csharp_common.target_framework_transition,
    toolchains = csharp_common.toolchains,
)

csharp_grpc_library = rule(
    doc = """Compiles Protocol Buffer and gRPC service definitions into a C# assembly library.

For each `service` it generates the client class and the service base class, the same code
`Grpc.Tools` generates for `<Protobuf GrpcServices="Both">`. That code needs the `Grpc.Core.Api`
package as well as `Google.Protobuf`:

```starlark
csharp_grpc_library(
    name = "echo_cs_grpc",
    proto = ":echo_proto",
    deps = [
        "@nuget//:Google.Protobuf",
        "@nuget//:Grpc.Core.Api",
    ],
)
```

A server or client app adds a transport such as `Grpc.AspNetCore` or `Grpc.Net.Client` to its own
deps.
""",
    implementation = _csharp_grpc_library_impl,
    attrs = _GRPC_ATTRS,
    cfg = csharp_common.target_framework_transition,
    toolchains = csharp_common.toolchains + [GRPC_TOOLCHAIN],
)

def _csharp_proto_sources_impl(ctx):
    generated = list(ctx.attr.proto[CSharpProtoGenInfo].srcs)
    if not generated:
        fail("No proto sources found in ProtoInfo provider")
    if ctx.attr.grpc:
        generated += ctx.attr.proto[CSharpGrpcGenInfo].srcs
    return [DefaultInfo(files = depset(generated))]

csharp_proto_sources = rule(
    doc = """Generates C# from the `.proto` files of one `proto_library`, without compiling it.
Put this target in the `srcs` of a `csharp_library`, `csharp_binary` or `csharp_test` to compile
the generated code into that target, as `dotnet build` does for a project's `Protobuf` items.
That target needs the `Google.Protobuf` package, and `Grpc.Core.Api` when `grpc` is True.""",
    implementation = _csharp_proto_sources_impl,
    attrs = {
        "grpc": attr.bool(
            default = False,
            doc = "Also generate gRPC client and service code with the `@rules_csharp_proto//csharp/toolchains:grpc_toolchain_type` toolchain.",
        ),
        "proto": attr.label(
            mandatory = True,
            providers = [ProtoInfo],
            aspects = [csharp_proto_aspect, csharp_grpc_aspect],
            doc = "The `proto_library` whose direct `.proto` files generate C#.",
        ),
    },
)
