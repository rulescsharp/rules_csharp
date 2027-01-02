"""Toolchain definitions and repository rules for rules_csharp."""

load(
    "@bazel_tools//tools/build_defs/repo:utils.bzl",
    "read_netrc",
    "read_user_netrc",
    "use_netrc",
)
load("//csharp/private:download.bzl", "download_and_extract")
load(
    "//csharp/private:sdk_versions.bzl",
    _DOTNET_ARTIFACTS = "DOTNET_ARTIFACTS",
    _DOTNET_REF_PACKS = "DOTNET_REF_PACKS",
    _DOTNET_RUNTIME_PACKS = "DOTNET_RUNTIME_PACKS",
)

# Where Microsoft publishes the SDK archives, as `{base}/Sdk/{version}/{archive}`.
DEFAULT_SDK_BASE = "https://builds.dotnet.microsoft.com/dotnet"

def sdk_archive_urls(version, rid, archive_ext, mirrors = [], url_templates = [], use_public_sources = True):
    """Returns the URLs to try for an SDK archive, mirrors first.

    Args:
      version: The SDK version, such as `10.0.100`.
      rid: The runtime identifier of the archive, such as `linux-x64`.
      archive_ext: `tar.gz` or `zip`.
      mirrors: Mirror base URLs, without a trailing slash.
      url_templates: Templates with `{mirror}`, `{version}`, `{archive}` and `{rid}`, expanded for each mirror.
      use_public_sources: Whether to end with Microsoft's download host.

    Returns:
      The list of candidate URLs.
    """
    archive = "dotnet-sdk-{}-{}.{}".format(version, rid, archive_ext)
    urls = [
        tmpl.format(archive = archive, mirror = base, rid = rid, version = version)
        for base in mirrors
        for tmpl in url_templates
    ]
    if use_public_sources:
        urls.append("{}/Sdk/{}/{}".format(DEFAULT_SDK_BASE, version, archive))
    return urls

def ref_pack_artifact(version, pack, sdk_checksums = {}, required = True):
    """Returns `(pack_version, nupkg, digest)` for a targeting pack of an SDK version.

    Checks built-in `DOTNET_REF_PACKS[version]` first (taking precedence over
    `sdk_checksums` band pins), then `sdk_checksums` for a matching
    `<pack>.<major.minor>.*.nupkg` entry (case-insensitive). Fails if neither pins it,
    or returns None when `required` is False.
    """
    if version in DOTNET_REF_PACKS:
        pack_version = DOTNET_REF_PACKS[version]["version"]
        return pack_version, "{}.{}.nupkg".format(pack.lower(), pack_version), DOTNET_REF_PACKS[version][pack]
    major_minor = ".".join(version.split(".")[:2])
    prefix = "{}.{}.".format(pack.lower(), major_minor)
    matches = sorted([
        (k, v)
        for k, v in sdk_checksums.items()
        if k.lower().startswith(prefix) and k.lower().endswith(".nupkg")
    ])
    if len(matches) > 1:
        fail("Multiple {} entries in sdk_checksums for .NET {}: {}".format(
            pack,
            major_minor,
            ", ".join([k for k, _ in matches]),
        ))
    if matches:
        key, digest = matches[0]
        pack_version = key[len(pack) + 1:-len(".nupkg")]
        return pack_version, "{}.{}.nupkg".format(pack.lower(), pack_version.lower()), digest
    if not required:
        return None
    fail("No checksum for {} of .NET SDK {}. Add {}.<pack version>.nupkg to sdk_checksums on the csharp.toolchain tag.".format(
        pack,
        version,
        pack.lower(),
    ))

DOTNET_ARTIFACTS = _DOTNET_ARTIFACTS
DOTNET_REF_PACKS = _DOTNET_REF_PACKS
DOTNET_RUNTIME_PACKS = _DOTNET_RUNTIME_PACKS

PLATFORMS = {
    "darwin_arm64": {
        "apphost_name": "apphost",
        "archive_ext": "tar.gz",
        "cpu": "@platforms//cpu:aarch64",
        "os": "@platforms//os:osx",
        "rid": "osx-arm64",
    },
    "darwin_x86_64": {
        "apphost_name": "apphost",
        "archive_ext": "tar.gz",
        "cpu": "@platforms//cpu:x86_64",
        "os": "@platforms//os:osx",
        "rid": "osx-x64",
    },
    "linux_arm64": {
        "apphost_name": "apphost",
        "archive_ext": "tar.gz",
        "cpu": "@platforms//cpu:aarch64",
        "os": "@platforms//os:linux",
        "rid": "linux-arm64",
    },
    "linux_x86_64": {
        "apphost_name": "apphost",
        "archive_ext": "tar.gz",
        "cpu": "@platforms//cpu:x86_64",
        "os": "@platforms//os:linux",
        "rid": "linux-x64",
    },
    "windows_arm64": {
        "apphost_name": "apphost.exe",
        "archive_ext": "zip",
        "cpu": "@platforms//cpu:aarch64",
        "os": "@platforms//os:windows",
        "rid": "win-arm64",
    },
    "windows_x86_64": {
        "apphost_name": "apphost.exe",
        "archive_ext": "zip",
        "cpu": "@platforms//cpu:x86_64",
        "os": "@platforms//os:windows",
        "rid": "win-x64",
    },
}

def version_to_tfm(version):
    """Derives target framework moniker from SDK version."""
    major = version.split(".")[0]
    return "net" + major + ".0"

def bazel_supports_path_mapping(bazel_version):
    """Whether this Bazel runs persistent workers with --experimental_output_paths=strip.

    Bazel 7 maps the worker's startup arguments but still starts an unsandboxed worker in the plain execroot,
    so its compiles can't find CscWorker.dll. Development builds report no version and count as new.

    Args:
      bazel_version: native.bazel_version, for example "9.3.1", "8.0.0rc1" or "".

    Returns:
      True from Bazel 8 on.
    """
    major = bazel_version.split(".")[0]
    return not major.isdigit() or int(major) >= 8

def _version_key(version):
    return [int(p) for p in version.split(".")]

def missing_sdk_hint(tfm):
    """What to add to MODULE.bazel when no toolchain matches a target framework.

    Names the newest SDK rules_csharp pins for the framework, else asks for a version with its checksums.
    Both only apply when dotnet_versions has no SDK for the framework.
    """
    known = [v for v in DOTNET_ARTIFACTS if version_to_tfm(v) == tfm]
    if known:
        return "If dotnet_versions of csharp.toolchain in MODULE.bazel has no {} SDK, add \"{}\" to it".format(
            tfm,
            max(known, key = _version_key),
        )
    if tfm:
        return "If dotnet_versions of csharp.toolchain in MODULE.bazel has no {} SDK, add its version to it along with its sdk_checksums".format(tfm)
    return "Add its .NET version to dotnet_versions of csharp.toolchain in MODULE.bazel along with its sdk_checksums"

def merge_dotnet_versions(root_versions, dep_versions):
    """Adds the SDKs dependencies ask for to the root module's SDKs.

    The root's version wins for each target framework it lists. For the others the
    newest version any dependency asks for wins, the way Bazel picks module versions.

    Args:
      root_versions: SDK versions of the root module.
      dep_versions: SDK versions of every dependency module, in any order.

    Returns:
      root_versions followed by one dependency version per target framework the root lacks.
    """
    root_tfms = [version_to_tfm(v) for v in root_versions]
    extra = {}
    for v in dep_versions:
        tfm = version_to_tfm(v)
        if tfm not in root_tfms and (tfm not in extra or _version_key(v) > _version_key(extra[tfm])):
            extra[tfm] = v
    return root_versions + sorted(extra.values(), key = _version_key)

def _resolve_netrc_auth(repository_ctx, urls):
    if repository_ctx.attr.netrc:
        netrc_data = read_netrc(repository_ctx, repository_ctx.attr.netrc)
    elif "NETRC" in repository_ctx.os.environ:
        netrc_data = read_netrc(repository_ctx, repository_ctx.os.environ["NETRC"])
    else:
        netrc_data = read_user_netrc(repository_ctx)
    auth_patterns = repository_ctx.attr.auth_patterns if hasattr(repository_ctx.attr, "auth_patterns") else {}
    return use_netrc(netrc_data, urls, auth_patterns)

# A checksummed archive extracts to the same files on any machine, so Bazel 8.3 and later can share the
# repository between output bases through the repo contents cache instead of extracting it into each one.
def _reproducible(repository_ctx):
    return repository_ctx.repo_metadata(reproducible = True) if hasattr(repository_ctx, "repo_metadata") else None

def _sdk_exec_impl(repository_ctx):
    version = repository_ctx.attr.dotnet_version
    rid = repository_ctx.attr.rid
    ext = repository_ctx.attr.archive_ext
    archive = "dotnet-sdk-{}-{}.{}".format(version, rid, ext)

    urls = list(repository_ctx.attr.urls)
    if not urls:
        urls = sdk_archive_urls(version, rid, ext)

    auth = _resolve_netrc_auth(repository_ctx, urls)
    type_ext = "zip" if ext == "zip" else "tar.gz"

    integrity = repository_ctx.attr.integrity if hasattr(repository_ctx.attr, "integrity") and repository_ctx.attr.integrity else ""
    sha256 = repository_ctx.attr.sha256 if hasattr(repository_ctx.attr, "sha256") and repository_ctx.attr.sha256 else ""

    if not integrity and not sha256:
        integrity = DOTNET_ARTIFACTS.get(version, {}).get(rid, "")

    if not integrity and not sha256:
        fail("No checksum for {}. Add it to sdk_checksums on the csharp.toolchain tag.".format(archive))

    download_kwargs = {
        "auth": auth,
        "type": type_ext,
        "url": urls,
    }
    if integrity:
        download_kwargs["integrity"] = integrity
    elif sha256:
        download_kwargs["sha256"] = sha256

    download_and_extract(repository_ctx, **download_kwargs)

    is_windows = "win" in rid
    dotnet_bin = "dotnet.exe" if is_windows else "dotnet"
    apphost_name = "apphost.exe" if is_windows else "apphost"

    csc_candidates = []
    sdk_dir = repository_ctx.path("sdk")
    if sdk_dir.exists:
        for v_dir in sdk_dir.readdir():
            cand = v_dir.get_child("Roslyn").get_child("bincore").get_child("csc.dll")
            if cand.exists:
                csc_candidates.append(cand)

    if not csc_candidates:
        fail("No sdk/*/Roslyn/bincore/csc.dll in the .NET SDK archive " + archive)

    build_content = """load("@rules_csharp//csharp/private:csc_worker.bzl", "csc_worker")

package(default_visibility = ["//visibility:public"])

exports_files(["{dotnet_bin}"])

filegroup(
    name = "dotnet_muxer",
    srcs = ["{dotnet_bin}"],
)

# Built by this SDK's csc on this SDK's platform, so an executor of any OS and CPU gets the same worker.
csc_worker(
    name = "csc_worker",
    compiler_files = [":csc_worker_files"],
    csc_dll = ":csc_dll",
    dotnet = "{dotnet_bin}",
    exec_compatible_with = ["{os}", "{cpu}"],
    refs = glob(["packs/Microsoft.NETCore.App.Ref/*/ref/*/*.dll"]),
)

filegroup(
    name = "csc_worker_files",
    srcs = glob([
        "{dotnet_bin}",
        "host/**",
        "shared/**",
        "sdk/*/Roslyn/bincore/**",
    ], allow_empty = True),
)

# What the SDK dotnet needs to run a framework-dependent app, such as the apphost patcher.
filegroup(
    name = "dotnet_runtime_files",
    srcs = glob([
        "{dotnet_bin}",
        "host/fxr/**",
        "shared/Microsoft.NETCore.App/**",
    ], allow_empty = True),
)

filegroup(
    name = "csc_dll",
    srcs = glob(["sdk/*/Roslyn/bincore/csc.dll"]),
)

# Writes and signs a macOS apphost the way dotnet build does.
filegroup(
    name = "host_model",
    srcs = glob(["sdk/*/Microsoft.NET.HostModel.dll"]),
)

# The CA analyzers and their AnalysisLevel configs that dotnet build passes to every .NET project.
filegroup(
    name = "net_analyzers",
    srcs = glob([
        "sdk/*/Sdks/Microsoft.NET.Sdk/analyzers/Microsoft.CodeAnalysis.NetAnalyzers.dll",
        "sdk/*/Sdks/Microsoft.NET.Sdk/analyzers/Microsoft.CodeAnalysis.CSharp.NetAnalyzers.dll",
        "sdk/*/Sdks/Microsoft.NET.Sdk/analyzers/build/config/analysislevel_*_default.globalconfig",
    ], allow_empty = True),
)

# The C# code style analyzers that the SDK passes when EnforceCodeStyleInBuild is on.
filegroup(
    name = "code_style_analyzers",
    srcs = glob([
        "sdk/*/Sdks/Microsoft.NET.Sdk/codestyle/cs/Microsoft.CodeAnalysis.CodeStyle.dll",
        "sdk/*/Sdks/Microsoft.NET.Sdk/codestyle/cs/Microsoft.CodeAnalysis.CodeStyle.Fixes.dll",
        "sdk/*/Sdks/Microsoft.NET.Sdk/codestyle/cs/Microsoft.CodeAnalysis.CSharp.CodeStyle.dll",
        "sdk/*/Sdks/Microsoft.NET.Sdk/codestyle/cs/Microsoft.CodeAnalysis.CSharp.CodeStyle.Fixes.dll",
    ], allow_empty = True),
)

# The ASP.NET Core analyzers that the Web SDK passes to every C# project.
filegroup(
    name = "web_analyzers",
    srcs = glob([
        "sdk/*/Sdks/Microsoft.NET.Sdk.Web/analyzers/cs/Microsoft.AspNetCore.Analyzers.dll",
        "sdk/*/Sdks/Microsoft.NET.Sdk.Web/analyzers/cs/Microsoft.AspNetCore.Mvc.Analyzers.dll",
    ], allow_empty = True),
)

# The Razor source generator that the Web SDK passes when a project has .razor or .cshtml files.
filegroup(
    name = "razor_generator",
    srcs = glob(["sdk/*/Sdks/Microsoft.NET.Sdk.Razor/source-generators/*.dll"], allow_empty = True),
)

filegroup(
    name = "host_pack",
    srcs = glob(["packs/Microsoft.NETCore.App.Host.{rid}/*/runtimes/{rid}/native/{apphost_name}"], allow_empty = True),
)

filegroup(
    name = "runtime_pack",
    srcs = glob([
        "shared/Microsoft.NETCore.App/**",
        "shared/Microsoft.AspNetCore.App/**",
        "host/fxr/**",
    ], allow_empty = True),
)

filegroup(
    name = "sdk_files",
    srcs = glob(["**/*"]),
)
""".format(
        apphost_name = apphost_name,
        cpu = PLATFORMS[repository_ctx.attr.platform]["cpu"],
        dotnet_bin = dotnet_bin,
        os = PLATFORMS[repository_ctx.attr.platform]["os"],
        rid = rid,
    )

    repository_ctx.file("BUILD.bazel", build_content)
    return _reproducible(repository_ctx)

sdk_exec = repository_rule(
    doc = "Downloads and extracts a .NET SDK, the dotnet_exec_<version>_<platform> repository with the build tools that run on its platform.",
    implementation = _sdk_exec_impl,
    attrs = {
        "archive_ext": attr.string(
            default = "tar.gz",
            doc = "Archive file extension string.",
        ),
        "auth_patterns": attr.string_dict(
            doc = "Host to authentication pattern mappings.",
        ),
        "dotnet_version": attr.string(
            doc = ".NET SDK version string.",
            mandatory = True,
        ),
        "integrity": attr.string(
            doc = "Expected Subresource Integrity hash string.",
        ),
        "netrc": attr.label(
            doc = "Authentication netrc configuration file label.",
        ),
        "platform": attr.string(
            doc = "Platform moniker string.",
            mandatory = True,
        ),
        "rid": attr.string(
            doc = "Runtime identifier string.",
            mandatory = True,
        ),
        "sha256": attr.string(
            doc = "Expected SHA-256 integrity hash string.",
        ),
        "urls": attr.string_list(
            doc = "Ordered candidate download URL list.",
        ),
    },
)

def _dotnet_archive_impl(repository_ctx):
    download_and_extract(
        repository_ctx,
        auth = _resolve_netrc_auth(repository_ctx, repository_ctx.attr.urls),
        integrity = repository_ctx.attr.integrity,
        output = repository_ctx.attr.add_prefix,
        type = repository_ctx.attr.type,
        url = repository_ctx.attr.urls,
    )
    build = repository_ctx.attr.build_file_content
    if "{package_overrides}" in build:
        build = build.replace("{package_overrides}", repr(_package_overrides(repository_ctx)))
    repository_ctx.file("BUILD.bazel", build)
    return _reproducible(repository_ctx)

def _package_overrides(repository_ctx):
    # A targeting pack's data/PackageOverrides.txt lists the packages it replaces as id|version lines.
    f = repository_ctx.path(repository_ctx.attr.add_prefix).get_child("data").get_child("PackageOverrides.txt")
    overrides = {}
    if f.exists:
        for line in repository_ctx.read(f).splitlines():
            package, _, version = line.strip().partition("|")
            if version:
                overrides[package.lower()] = version
    return overrides

# http_archive only takes netrc as a path, so the packs and coverlet get the SDK's netrc label and auth_patterns through this.
dotnet_archive = repository_rule(
    doc = "Downloads a .NET pack, runtime or tool archive with the netrc and auth_patterns of the csharp.toolchain tag.",
    implementation = _dotnet_archive_impl,
    attrs = {
        "add_prefix": attr.string(
            doc = "Directory to extract the archive into.",
        ),
        "auth_patterns": attr.string_dict(
            doc = "Host to authentication pattern mappings.",
        ),
        "build_file_content": attr.string(
            doc = "BUILD.bazel file content.",
            mandatory = True,
        ),
        "integrity": attr.string(
            doc = "Expected Subresource Integrity hash string.",
            mandatory = True,
        ),
        "netrc": attr.label(
            doc = "Authentication netrc configuration file label.",
        ),
        "type": attr.string(
            doc = "Archive type, or empty to take it from the URL.",
        ),
        "urls": attr.string_list(
            doc = "Ordered candidate download URL list.",
            mandatory = True,
        ),
    },
)

def _csharp_toolchains_hub_impl(repository_ctx):
    lines = [
        "load(\"@bazel_skylib//:bzl_library.bzl\", \"bzl_library\")",
        "load(\"@rules_csharp//csharp/private:toolchain_impl.bzl\", \"csharp_toolchain\")",
        "package(default_visibility = [\"//visibility:public\"])",
        "",
        "bzl_library(name = \"defs_bzl\", srcs = [\"defs.bzl\"])",
        "",
    ]

    versions = repository_ctx.attr.dotnet_versions
    newest = max(versions, key = _version_key)
    default = repository_ctx.attr.default_version or newest

    # Binaries search only the dotnet directory next to the app, an option that the apphost of .NET 9
    # and later carries. Every target framework stamps that apphost, net8.0 included.
    if int(newest.split(".")[0]) < 9:
        fail("csharp.toolchain dotnet_versions needs an SDK of .NET 9 or later, whose apphost csharp_binary stamps for every target_framework. Got: {}.".format(", ".join(versions)))
    newest_slug = newest.replace(".", "_")

    # The Bazel that runs the build, since Bazel fetches the repo again when its version changes.
    supports_path_mapping = bazel_supports_path_mapping(native.bazel_version)
    for tfm in [""] + [version_to_tfm(v) for v in versions]:
        lines.append("""config_setting(
    name = "target_framework_{name}",
    flag_values = {{"@rules_csharp//csharp/settings:target_framework": "{tfm}"}},
)
""".format(name = tfm or "default", tfm = tfm))

    for version in versions:
        v_slug = version.replace(".", "_")
        tfm = version_to_tfm(version)
        target_settings = [tfm] + (["default"] if version == default else [])

        for exec_p, exec_info in PLATFORMS.items():
            for target_p, target_info in PLATFORMS.items():
                impl_name = "csharp_toolchain_{}_{}_{}".format(v_slug, exec_p, target_p)

                # Like dotnet build, every target framework compiles with the newest SDK, which takes the
                # framework's APIs from its reference pack. Those are the same for every RID, so they never
                # come from the target's SDK.

                # What the app runs on comes from its target's runtime and apphost, without the target's SDK when the versions are known.
                runtime_repo = "dotnet_runtime_{}_{}".format(v_slug, target_p) if version in repository_ctx.attr.runtime_versions else "dotnet_exec_{}_{}".format(v_slug, target_p)
                apphost_repo = "dotnet_apphost_{}_{}".format(newest_slug, target_p) if newest in repository_ctx.attr.runtime_versions else "dotnet_exec_{}_{}".format(newest_slug, target_p)
                tc_name = "toolchain_{}_{}_{}".format(v_slug, exec_p, target_p)

                lines.append("""csharp_toolchain(
    name = "{impl_name}",
    dotnet_muxer = "@dotnet_exec_{newest_slug}_{exec_p}//:dotnet_muxer",
    csc_dll = "@dotnet_exec_{newest_slug}_{exec_p}//:csc_dll",
    csc_worker = "@dotnet_exec_{newest_slug}_{exec_p}//:csc_worker",
    csc_worker_files = ["@dotnet_exec_{newest_slug}_{exec_p}//:csc_worker_files"],
    dotnet_runtime_files = ["@dotnet_exec_{newest_slug}_{exec_p}//:dotnet_runtime_files"],
    ref_pack = ["@{ref}//:ref_pack"],
    ref_pack_analyzers = ["@{ref}//:ref_pack_analyzers"],
    aspnetcore_ref_pack = ["@{aspnetcore_ref}//:aspnetcore_ref_pack"],
    aspnetcore_ref_pack_analyzers = ["@{aspnetcore_ref}//:aspnetcore_ref_pack_analyzers"],
    package_overrides = "@{ref}//:package_overrides",
    aspnetcore_package_overrides = "@{aspnetcore_ref}//:package_overrides",
    host_model = "@dotnet_exec_{newest_slug}_{exec_p}//:host_model",
    host_pack = "@{apphost_repo}//:host_pack",
    runtime_muxer = "@{runtime_repo}//:dotnet_muxer",
    runtime_pack = ["@{runtime_repo}//:runtime_pack"],
    sdk_files = ["@dotnet_exec_{newest_slug}_{exec_p}//:sdk_files"],
    target_framework = "{tfm}",
    target_rid = "{target_rid}",
    host_rid = "{host_rid}",
    code_style_analyzers = ["@dotnet_exec_{newest_slug}_{exec_p}//:code_style_analyzers"],
    net_analyzers = ["@dotnet_exec_{newest_slug}_{exec_p}//:net_analyzers"],
    razor_generator = ["@dotnet_exec_{newest_slug}_{exec_p}//:razor_generator"],
    web_analyzers = ["@dotnet_exec_{newest_slug}_{exec_p}//:web_analyzers"],
    trim_analyzers = ["@{illink}//:trim_analyzers"],
    sdk_version = "{newest}",
    supports_path_mapping = {supports_path_mapping},
)
""".format(
                    aspnetcore_ref = "dotnet_aspnetcore_ref_" + v_slug,
                    apphost_repo = apphost_repo,
                    exec_p = exec_p,
                    host_rid = exec_info["rid"],
                    illink = "dotnet_illink_" + v_slug,
                    impl_name = impl_name,
                    newest = newest,
                    newest_slug = newest_slug,
                    supports_path_mapping = supports_path_mapping,
                    ref = "dotnet_ref_" + v_slug,
                    runtime_repo = runtime_repo,
                    target_p = target_p,
                    target_rid = target_info["rid"],
                    tfm = tfm,
                    v_slug = v_slug,
                ))

                for setting in target_settings:
                    lines.append("""toolchain(
    name = "{tc_name}",
    toolchain_type = "@rules_csharp//csharp:toolchain_type",
    toolchain = ":{impl_name}",
    exec_compatible_with = [
        "{exec_os}",
        "{exec_cpu}",
    ],
    target_compatible_with = [
        "{target_os}",
        "{target_cpu}",
    ],
    target_settings = [":target_framework_{setting}"],
)
""".format(
                        exec_cpu = exec_info["cpu"],
                        exec_os = exec_info["os"],
                        impl_name = impl_name,
                        setting = setting,
                        target_cpu = target_info["cpu"],
                        target_os = target_info["os"],
                        tc_name = tc_name if setting == tfm else tc_name + "_default",
                    ))

    repository_ctx.file("BUILD.bazel", "\n".join(lines))
    repository_ctx.file("defs.bzl", "DEFAULT_TARGET_FRAMEWORK = \"{}\"\nSUPPORTS_PATH_MAPPING = {}\n".format(version_to_tfm(default), supports_path_mapping))

csharp_toolchains_hub = repository_rule(
    doc = "Generates toolchain target declarations for all platform combinations.",
    implementation = _csharp_toolchains_hub_impl,
    attrs = {
        "default_version": attr.string(
            doc = "Version whose target framework applies to targets with no target_framework. Defaults to the newest in dotnet_versions.",
        ),
        "dotnet_versions": attr.string_list(
            default = ["8.0.428", "9.0.321", "10.0.116"],
            doc = "Supported .NET SDK version strings.",
        ),
        "runtime_versions": attr.string_list(
            doc = "SDK versions whose runtime and apphost have the repositories dotnet_runtime_<version>_<platform> and dotnet_apphost_<version>_<platform>. The others run on the files in the target platform's SDK.",
        ),
    },
)
