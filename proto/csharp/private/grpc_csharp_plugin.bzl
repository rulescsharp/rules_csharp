"""Fetches grpc_csharp_plugin from the Grpc.Tools NuGet package."""

load("@bazel_tools//tools/build_defs/repo:utils.bzl", "read_netrc", "read_user_netrc", "use_netrc")

# The gRPC project builds the plugin in Grpc.Tools for each host it supports.
_VERSION = "2.85.0"
_SHA256 = "122c2e9a0f73b06a77f51b1753fee810eaa72966a798887cb43fd9aa7a42b6ed"

# The Grpc.Tools folder for each exec platform, as (os, cpu, folder).
_PLATFORMS = [
    ("linux", "x86_64", "linux_x64"),
    ("linux", "aarch64", "linux_arm64"),
    ("linux", "x86_32", "linux_x86"),
    ("macos", "x86_64", "macosx_universal"),
    ("macos", "aarch64", "macosx_universal"),
    ("windows", "x86_64", "windows_x64"),
    ("windows", "x86_32", "windows_x86"),
    # Grpc.Tools has no Arm64 Windows build and runs its x86 one there under emulation, like its MSBuild targets.
    ("windows", "aarch64", "windows_x86"),
]

def _plugin(os, folder):
    return "tools/{}/grpc_csharp_plugin{}".format(folder, ".exe" if os == "windows" else "")

_NUPKG = "grpc.tools.{}.nupkg".format(_VERSION)

def plugin_urls(mirror_urls, use_public_sources):
    """Returns the Grpc.Tools URLs to try, in order.

    Each mirror serves the package at its root, like coverlet.console for the
    csharp extension, or as a NuGet flat container. nuget.org comes last unless
    use_public_sources is False.
    """
    urls = []
    for mirror in mirror_urls:
        base = mirror.rstrip("/")
        urls.append("{}/{}".format(base, _NUPKG))
        urls.append("{}/grpc.tools/{}/{}".format(base, _VERSION, _NUPKG))
    if use_public_sources:
        urls.append("https://api.nuget.org/v3-flatcontainer/grpc.tools/{}/{}".format(_VERSION, _NUPKG))
    return urls

def _auth(rctx, urls):
    if rctx.attr.netrc:
        netrc = read_netrc(rctx, rctx.attr.netrc)
    elif "NETRC" in rctx.os.environ:
        netrc = read_netrc(rctx, rctx.os.environ["NETRC"])
    else:
        netrc = read_user_netrc(rctx)
    return use_netrc(netrc, urls, rctx.attr.auth_patterns)

def _grpc_csharp_plugin_impl(rctx):
    urls = plugin_urls(rctx.attr.mirror_urls, rctx.attr.use_public_sources)
    if not urls:
        fail(
            "grpc.tools sets use_public_sources = False and has no mirror_urls, so Grpc.Tools {} ".format(_VERSION) +
            "can't be downloaded. Add a mirror that serves {} to mirror_urls, ".format(_NUPKG) +
            "or register your own proto_lang_toolchain for " +
            "@rules_csharp_proto//csharp/toolchains:grpc_toolchain_type ahead of the default one.",
        )
    rctx.download_and_extract(
        url = urls,
        sha256 = _SHA256,
        type = "zip",
        auth = _auth(rctx, urls),
    )

    # NuGet zips carry no Unix file modes, so the binaries extract without the executable bit.
    if not rctx.os.name.lower().startswith("windows"):
        unix = {_plugin(os, folder): None for os, _, folder in _PLATFORMS if os != "windows"}
        result = rctx.execute(["chmod", "+x"] + list(unix))
        if result.return_code != 0:
            fail("chmod of grpc_csharp_plugin failed: " + result.stderr)

    build = ['package(default_visibility = ["//visibility:public"])', ""]
    branches = []
    for os, cpu, folder in _PLATFORMS:
        name = "{}_{}".format(os, cpu)
        build.append("config_setting(name = {}, constraint_values = [{}, {}])".format(
            repr(name),
            repr("@platforms//os:" + os),
            repr("@platforms//cpu:" + cpu),
        ))
        branches.append("        {}: {},".format(repr(":" + name), repr(_plugin(os, folder))))
    build += [
        "",
        "alias(",
        '    name = "grpc_csharp_plugin",',
        "    actual = select({",
    ] + branches + [
        "    }, no_match_error = " + repr(
            "Grpc.Tools {} has no grpc_csharp_plugin for this exec platform. ".format(_VERSION) +
            "Set plugin on csharp_grpc_library to a grpc_csharp_plugin that runs on it.",
        ) + "),",
        ")",
    ]
    rctx.file("BUILD.bazel", "\n".join(build) + "\n")

grpc_csharp_plugin = repository_rule(
    implementation = _grpc_csharp_plugin_impl,
    attrs = {
        "auth_patterns": attr.string_dict(),
        "mirror_urls": attr.string_list(),
        "netrc": attr.label(),
        "use_public_sources": attr.bool(default = True),
    },
    doc = "Downloads Grpc.Tools and exposes grpc_csharp_plugin for the exec platform.",
)
