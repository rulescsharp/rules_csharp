"""Module extension for where rules_csharp_proto downloads Grpc.Tools from."""

load("//csharp/private:grpc_csharp_plugin.bzl", "grpc_csharp_plugin")

tools_tag = tag_class(
    doc = """Sets where the default gRPC toolchain downloads Grpc.Tools from.

The package comes from `mirror_urls` first, each tried as
`{mirror}/grpc.tools.<version>.nupkg` and then as a NuGet flat container,
`{mirror}/grpc.tools/<version>/grpc.tools.<version>.nupkg`, then from nuget.org.
Set `use_public_sources = False` to download only from the mirrors. Bazel only
downloads it when a build uses the default gRPC toolchain, so a build that
registers its own `proto_lang_toolchain` for
`@rules_csharp_proto//csharp/toolchains:grpc_toolchain_type` needs neither.
""",
    attrs = {
        "auth_patterns": attr.string_dict(
            doc = "Host to authentication pattern mappings.",
        ),
        "mirror_urls": attr.string_list(
            doc = "Candidate mirror base URL list.",
        ),
        "netrc": attr.label(
            doc = "Authentication netrc configuration file label.",
        ),
        "use_public_sources": attr.bool(
            default = True,
            doc = """Whether to fall back to nuget.org after the mirrors.

When False, Grpc.Tools comes only from `mirror_urls`, and Bazel never contacts
nuget.org for it. With no mirror, a build that uses the default gRPC toolchain
fails and says how to provide the plugin. Once any `grpc.tools` tag turns it
off, other tags can't turn it back on.""",
        ),
    },
)

def _grpc_impl(module_ctx):
    mirror_urls = []
    netrc = None
    auth_patterns = {}
    use_public_sources = True

    # The root module's tags win over its dependencies' tags.
    tags = [t for mod in module_ctx.modules if not mod.is_root for t in mod.tags.tools]
    tags += [t for mod in module_ctx.modules if mod.is_root for t in mod.tags.tools]
    for tag in tags:
        if tag.mirror_urls:
            mirror_urls = tag.mirror_urls
        if tag.netrc:
            netrc = tag.netrc
        if tag.auth_patterns:
            auth_patterns = tag.auth_patterns

        # Once any tag turns public sources off they stay off, so another tag can't quietly turn them back on.
        use_public_sources = use_public_sources and tag.use_public_sources

    grpc_csharp_plugin(
        name = "grpc_csharp_plugin",
        auth_patterns = auth_patterns,
        mirror_urls = mirror_urls,
        netrc = netrc,
        use_public_sources = use_public_sources,
    )

grpc = module_extension(
    implementation = _grpc_impl,
    tag_classes = {"tools": tools_tag},
)
