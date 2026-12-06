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

def proto_to_csharp_basename(proto_file):
    base = proto_file.basename
    if base.endswith(".proto"):
        base = base[:-6]
    parts = base.split("_")
    return "".join([p[0].upper() + p[1:] if len(p) > 0 else "" for p in parts])

def lang_toolchain(ctx, toolchain_type):
    toolchain = ctx.toolchains[toolchain_type]
    if not toolchain:
        fail("No toolchain registered for " + str(toolchain_type))
    return toolchain.proto

def _csharp_proto_aspect_impl(target, ctx):
    proto_info = target[ProtoInfo]
    if not proto_info.direct_sources:
        return [CSharpProtoGenInfo(srcs = [])]

    # protoc writes C# files flat into --csharp_out, named after the .proto file.
    generated = [
        ctx.actions.declare_file("{}_cs/{}.cs".format(ctx.label.name, proto_to_csharp_basename(p)))
        for p in proto_info.direct_sources
    ]
    proto_common.compile(
        actions = ctx.actions,
        proto_info = proto_info,
        proto_lang_toolchain_info = lang_toolchain(ctx, PROTO_TOOLCHAIN),
        generated_files = generated,
        plugin_output = generated[0].dirname,
    )
    return [CSharpProtoGenInfo(srcs = generated)]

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
