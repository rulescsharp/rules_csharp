"""The aspects that run protoc on a proto_library for the rules in //csharp:defs.bzl."""

load("@protobuf//bazel/common:proto_common.bzl", "proto_common")
load("@protobuf//bazel/common:proto_info.bzl", "ProtoInfo")

PROTO_TOOLCHAIN = Label("//csharp/toolchains:proto_toolchain_type")
GRPC_TOOLCHAIN = Label("//csharp/toolchains:grpc_toolchain_type")

CSharpProtoGenInfo = provider(
    doc = "The C# protoc wrote for the direct sources of a proto_library.",
    fields = {"srcs": "list of generated .cs Files"},
)

CSharpGrpcGenInfo = provider(
    doc = "The gRPC C# the plugin wrote for the direct sources of a proto_library.",
    fields = {"srcs": "list with the directory of generated .cs files"},
)

def lang_toolchain(ctx, toolchain_type):
    toolchain = ctx.toolchains[toolchain_type]
    if not toolchain:
        fail("No toolchain registered for " + str(toolchain_type))
    return toolchain.proto

def _csharp_proto_aspect_impl(target, ctx):
    proto_info = target[ProtoInfo]
    if not proto_info.direct_sources:
        return [CSharpProtoGenInfo(srcs = [])]

    # protoc puts each C# file under a directory per namespace part (base_namespace= in the
    # toolchain), so .proto files with the same basename in different packages don't collide.
    generated = ctx.actions.declare_directory(ctx.label.name + "_cs")
    proto_common.compile(
        actions = ctx.actions,
        proto_info = proto_info,
        proto_lang_toolchain_info = lang_toolchain(ctx, PROTO_TOOLCHAIN),
        generated_files = [generated],
        plugin_output = generated.path,
    )
    return [CSharpProtoGenInfo(srcs = [generated])]

csharp_proto_aspect = aspect(
    implementation = _csharp_proto_aspect_impl,
    required_providers = [ProtoInfo],
    toolchains = [PROTO_TOOLCHAIN],
)

def grpc_generate(ctx, name, proto_info, proto_lang_toolchain_info):
    # The plugin writes <Name>Grpc.cs only for a .proto that has a service, so its output is a directory.
    grpc_dir = ctx.actions.declare_directory(name)
    proto_common.compile(
        actions = ctx.actions,
        proto_info = proto_info,
        proto_lang_toolchain_info = proto_lang_toolchain_info,
        generated_files = [grpc_dir],
        plugin_output = grpc_dir.path,
    )
    return grpc_dir

def _csharp_grpc_aspect_impl(target, ctx):
    proto_info = target[ProtoInfo]
    if not proto_info.direct_sources:
        return [CSharpGrpcGenInfo(srcs = [])]
    grpc_dir = grpc_generate(ctx, ctx.label.name + "_cs_grpc", proto_info, lang_toolchain(ctx, GRPC_TOOLCHAIN))
    return [CSharpGrpcGenInfo(srcs = [grpc_dir])]

csharp_grpc_aspect = aspect(
    implementation = _csharp_grpc_aspect_impl,
    required_providers = [ProtoInfo],
    toolchains = [GRPC_TOOLCHAIN],
)

# The .proto files a csharp_proto_library and its proto deps compile to C#.
CSharpProtoSourcesInfo = provider(
    doc = "The .proto files a csharp_proto_library and its proto deps compile to C#.",
    fields = {"sources": "depset of .proto Files"},
)

CSharpProtoSourcesAspectInfo = provider(
    doc = "The .proto files compiled to C# by a target and the C# dependencies it re-exports.",
    fields = {"sources": "depset of .proto Files"},
)

def _csharp_proto_sources_aspect_impl(target, ctx):
    transitive = [target[CSharpProtoSourcesInfo].sources] if CSharpProtoSourcesInfo in target else []
    transitive += [
        d[CSharpProtoSourcesAspectInfo].sources
        for attr in ("deps", "exports")
        for d in getattr(ctx.rule.attr, attr, [])
        if CSharpProtoSourcesAspectInfo in d
    ]
    return [CSharpProtoSourcesAspectInfo(sources = depset(transitive = transitive))]

csharp_proto_sources_aspect = aspect(
    implementation = _csharp_proto_sources_aspect_impl,
    attr_aspects = ["deps", "exports"],
)
