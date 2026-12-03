"""Protobuf and gRPC rules for rules_csharp.

These rules live in the `rules_csharp_proto` module so the core `rules_csharp` module carries no
protobuf dependency. Add both modules to `MODULE.bazel`:

```starlark
bazel_dep(name = "rules_csharp", version = "0.5.0")
bazel_dep(name = "rules_csharp_proto", version = "0.5.0")
```

Then load the rules from this file:

```starlark
load("@rules_csharp_proto//csharp:defs.bzl", "csharp_grpc_library", "csharp_proto_library")
```

Each `csharp_proto_library` compiles the `.proto` files of one `proto_library`. When `order.proto`
imports `money.proto` from another `proto_library`, give that one its own `csharp_proto_library`
and put it in `deps` or `exports`. List it there directly, since a `csharp_library` that re-exports
it isn't seen. Protos whose C# ships in a NuGet package other than `Google.Protobuf` need their own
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

On Bazel 7 and 8 also add `common --incompatible_enable_proto_toolchain_resolution`, or
`proto_library` keeps building protoc from source. Bazel 7's default C++ toolchain can't build it.
"""

load("@protobuf//bazel/common:proto_info.bzl", "ProtoInfo")
load("@rules_csharp//csharp/private:common.bzl", "target_framework_transition")
load("@rules_csharp//csharp/private:compile.bzl", "COMMON_ATTRS", "compile_impl")

_PROTO_TOOLCHAIN = Label("@protobuf//bazel/private:proto_toolchain_type")

_PROTOBUF_REPO = Label("@protobuf//:BUILD").repo_name

_CSharpProtoSourcesInfo = provider(
    doc = "The .proto files a csharp_proto_library and its proto deps compile to C#.",
    fields = {"sources": "depset of .proto Files"},
)

def _proto_to_csharp_basename(proto_file):
    base = proto_file.basename
    if base.endswith(".proto"):
        base = base[:-6]
    parts = base.split("_")
    return "".join([p[0].upper() + p[1:] if len(p) > 0 else "" for p in parts])

def _label(label):
    return str(label) if label.repo_name else "//{}:{}".format(label.package, label.name)

def _proto_common_impl(ctx, is_grpc = False):
    proto_info = ctx.attr.proto[ProtoInfo]

    # protoc writes C# only for direct_sources, so every other proto this one imports has to come
    # from a csharp_proto_library in deps or exports. The protobuf module's own protos ship in
    # Google.Protobuf. Paths are compared by short_path because a dep on another target_framework
    # sees the same proto under another output root.
    covered = depset(proto_info.direct_sources, transitive = [
        d[_CSharpProtoSourcesInfo].sources
        for d in ctx.attr.deps + ctx.attr.exports
        if _CSharpProtoSourcesInfo in d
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

    generated_cs = []
    protoc_outputs = []

    for p in proto_info.direct_sources:
        base_name = _proto_to_csharp_basename(p)
        cs_file = ctx.actions.declare_file(base_name + ".cs")
        generated_cs.append(cs_file)
        protoc_outputs.append(cs_file)

    if not generated_cs:
        fail("No proto sources found in ProtoInfo provider")

    out_dir = generated_cs[0].dirname
    args = ctx.actions.args()

    # protoc names a file by the first -I root that contains it, so the roots go in the order protobuf's
    # proto_common.compile uses: virtual imports, then generated external files, then the rest, and "." last.
    # Otherwise a generated or prefixed proto gets its execution path as its name.
    paths = proto_info.transitive_proto_path.to_list() if hasattr(proto_info, "transitive_proto_path") else []
    roots = [[], [], []]
    for path in paths:
        if path == ".":
            continue
        depth = path.count("/")
        tier = 0 if depth > 4 else (1 if depth > 2 else 2)
        if path not in roots[tier]:
            roots[tier].append(path)
    for path in roots[0] + roots[1] + roots[2] + ["."]:
        args.add("-I" + path)

    args.add("--csharp_out=" + out_dir)

    tools = []
    if is_grpc:
        # The plugin writes <Name>Grpc.cs only for a .proto that has a service, so its output is a directory.
        grpc_dir = ctx.actions.declare_directory(ctx.label.name + "_grpc")
        generated_cs.append(grpc_dir)
        protoc_outputs.append(grpc_dir)
        plugin = ctx.executable.plugin
        tools.append(plugin)
        args.add("--plugin=protoc-gen-grpc=" + plugin.path)
        args.add("--grpc_out=" + grpc_dir.path)

    for p in proto_info.direct_sources:
        args.add(p.path)

    ctx.actions.run(
        toolchain = _PROTO_TOOLCHAIN,
        mnemonic = "ProtocGenCSharp" if not is_grpc else "ProtocGenCSharpGrpc",
        executable = ctx.toolchains[_PROTO_TOOLCHAIN].proto.proto_compiler,
        arguments = [args],
        inputs = proto_info.transitive_sources,
        outputs = protoc_outputs,
        tools = tools,
        progress_message = "Generating C# proto bindings for %{label}",
    )

    return compile_impl(ctx, extra_srcs = generated_cs) + [_CSharpProtoSourcesInfo(sources = covered)]

def _csharp_proto_library_impl(ctx):
    return _proto_common_impl(ctx, is_grpc = False)

def _csharp_grpc_library_impl(ctx):
    return _proto_common_impl(ctx, is_grpc = True)

_PROTO_ATTRS = dict(COMMON_ATTRS)
_PROTO_ATTRS.update({
    "proto": attr.label(
        mandatory = True,
        providers = [ProtoInfo],
        doc = "The `proto_library` whose `.proto` files this target compiles to C#. Protos it " +
              "imports from other `proto_library` targets aren't compiled here. Put a " +
              "`csharp_proto_library` for each of those directly in `deps` or `exports`, the same " +
              "as a `ProjectReference` to the project that compiles them. A `csharp_library` that " +
              "re-exports one isn't seen. Analysis fails and names the missing protos otherwise. The well-known types such as `google/protobuf/timestamp.proto` come " +
              "from the `Google.Protobuf` package.",
    ),
})

_GRPC_ATTRS = dict(_PROTO_ATTRS)
_GRPC_ATTRS.update({
    "plugin": attr.label(
        default = Label("@grpc_csharp_plugin"),
        executable = True,
        cfg = "exec",
        allow_single_file = True,
        doc = "The protoc plugin that writes the gRPC client and service code. The default is " +
              "`grpc_csharp_plugin` from the `Grpc.Tools` 2.85.0 NuGet package, picked for the exec " +
              "platform (Linux x64, arm64 and x86, macOS, Windows x64 and x86). Set it to use another " +
              "build of the plugin, for example one built from source with the `grpc` module.",
    ),
})

csharp_proto_library = rule(
    doc = "Compiles Protocol Buffer definitions into a C# assembly library.",
    implementation = _csharp_proto_library_impl,
    attrs = _PROTO_ATTRS,
    cfg = target_framework_transition,
    toolchains = ["@rules_csharp//csharp:toolchain_type", _PROTO_TOOLCHAIN],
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
    cfg = target_framework_transition,
    toolchains = ["@rules_csharp//csharp:toolchain_type", _PROTO_TOOLCHAIN],
)
