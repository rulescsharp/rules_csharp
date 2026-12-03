"""Toolchain definitions and repository rules for rules_csharp."""

load(
    "@bazel_tools//tools/build_defs/repo:utils.bzl",
    "read_netrc",
    "read_user_netrc",
    "use_netrc",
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

# SRI integrity of each built-in SDK archive, by version and runtime identifier.
DOTNET_ARTIFACTS = {
    "8.0.403": {
        "linux-arm64": "sha256-5rU53mNLXEDYZjHl41SIr22+aCIp42c3UmHGNa1ejLA=",
        "linux-x64": "sha256-98MfE5dESquRr7742KRuNlMUQ/rO1g+p1AcM8VqBslY=",
        "osx-arm64": "sha256-8iVXW0Sx9JrMDFi+kq0/T/bnuPT0NJeUR4wrJtdRywU=",
        "osx-x64": "sha256-dMsEfqhP1xfQN5a0nmry4Z5Y2Xb65hVxCYURBs/pnF4=",
        "win-arm64": "sha256-+u8yOF3FOLUuvLJ+gIsoRk8G1H95p4GJo9w+0/aSgrk=",
        "win-x64": "sha256-xFlVCj3Hfjoq821b+INnRmA/cvyg5sFCy/JT1LwfC8c=",
    },
    "8.0.428": {
        "linux-arm64": "sha512-vMEAkeQEuq7AHVOL6L1xJaM6gzhZSmp5WxA2EorOdHpFDT8UgvFiELan7pN7kRSIZ2EJFW7CyQXOMQMLrbGw8g==",
        "linux-x64": "sha512-MyEruZor8AOXPUEQbH6P6UIIoSlY/2AdSkdr43lAPIWn3JGDpuxk37RN7XECllvgnzWt0XWOaOklG654kde3vw==",
        "osx-arm64": "sha512-wpMM5jY0FxZRQuVhCZLfFDCxz5P0tawxAn2mEaa8CJpz5wYu7QIAvj5KMtuJOpLIb8J4FqU1IeWwQar7oKoSFQ==",
        "osx-x64": "sha512-Jzv8ofW1AZ1NvsR9zjVD6+glUQk04vuG9UM8oy4GkKgkJh0eVhqdMUC4+AYEjcGigMl5BY3gqWbBrMZyq/fAuw==",
        "win-arm64": "sha512-kJQ35gAb3TtfmloJFPmQwWX1aHVwQwRCYx3qh3Xdv15vs+t4QMu7qvANSDCiBdG+aPTgSNS7U07FoDztD0uD+Q==",
        "win-x64": "sha512-zOHcXPssW3Pd2dNlj2AJ3rhb46WNvsRKbf45ELsysEStL8a7KMd63tcMcycKIE0gf+eQ3Lgv/KbHtCwTNbUcIQ==",
    },
    "9.0.200": {
        "linux-arm64": "sha256-MmYEWpuKU2LcoOFIomM4XprpSSDW8vVoAq0tWZaYi6s=",
        "linux-x64": "sha256-wHKBoKu9LDIA5w/JTTdLrq37tDycP+kMYDglNVW4QzU=",
        "osx-arm64": "sha256-Pz7z60V/QIUozjYkwQg6NdMtMKQ+Vw4uzbXyGIw6NXY=",
        "osx-x64": "sha256-nHHaP/zJviknMHLK44J8Aci4FCr2oTIvyODhHAky0sQ=",
        "win-arm64": "sha256-o/4ACtdnOFPRawI/SKiPgds8Of1Mo0UToHgjkMBpQVY=",
        "win-x64": "sha256-5JPKfoBRdyyrR6++1TgbVe1QAZ0ET5ERyEv26DAGLYg=",
    },
    "9.0.321": {
        "linux-arm64": "sha512-W0fl+FxYQdHRiaJk4TOGDXQwf0hTcjKgOsO9OdK6QUE6h78n16dFeeF110VpMsCEFxgQPWnh689lOc9GPA8U7w==",
        "linux-x64": "sha512-YSuujpC+bmm2W5BGR7iKKNDYxNee1LII2f36Yas0vlfm/QGKtGw4l9wIqtIDOAEw5q8+dI90KgmqEfjxicq36A==",
        "osx-arm64": "sha512-K0//Wocs4hT/vhwAG4iauRo3yMVJWa2zfX8g9sssTDAxbjkmvPu5XlbNxUGrA5PsxVufBwCyTyQwVswYbzgIEg==",
        "osx-x64": "sha512-dCRqIkO6l1qYrhmpXehrmjHmVNfW38K+dGTs8RUdO90vySWt1OHjW9yCmsr/lSkSwsqBMnXjxSyfATu1dbheWg==",
        "win-arm64": "sha512-Ygjze7IofbloUvVq1Yl86Ui9NCmiJiIrwZaCNPKnuYF4caIxxrD7XOJx3WSr5PJqBg65V09vd1JdpV4eiyKyjw==",
        "win-x64": "sha512-utSBiSe4DPg2w7WGXl6cvHfCu+5oz89RMHot3mRFRnGeiKd+v5Zku8sYSKDWBthiaYKvEXsVc0S2xdqTNp8c8w==",
    },
    "10.0.100": {
        "linux-arm64": "sha256-tkJa7vYAmi1Ce/YAos0C+d1qxgjmutAh/S+C9oWRR5M=",
        "linux-x64": "sha256-qWMcxr+tDvFnODrGVLVCVLrZWm+0tvQwn6ePVYBV5jc=",
        "osx-arm64": "sha256-cbOBXvjYOmu+v4YnpWY5YAGT8i1OpqbeL3GFXEs+Y/0=",
        "osx-x64": "sha256-2P1uPy45PK0wB5TUOuJtAfnbMTVslTgbz7nT1/ZtGH4=",
        "win-arm64": "sha256-PXw7FowooI9lA8+uH+erha6R+EfNvTjna7SKyxbDW2o=",
        "win-x64": "sha256-zgm2BjfFJaXM0zaJYtyTbfEBQdOX4wX1QGMY9h2mZwk=",
    },
    "10.0.115": {
        "linux-arm64": "sha512-PS/GGjkT47pl8cYYjwoZPFjrIZwx/dGaDQerL07GY/w8UzjtM4KUG6xF9mbGybWNkIKnRkIjJE48pLGCldFkoA==",
        "linux-x64": "sha512-Ab8EjPBJWnzna+B7liPThcnZ8XIjfQJn3tJcMfSxlgTXTx0yjQ7l/mvPsjyyDEH7ByybhPzmWCwg7bHj2T6gEg==",
        "osx-arm64": "sha512-om4EkynKLgkSiCu10tI0K3jeibQDA99Gokl3R0WiZanv8F5PNOaGmitht8j8YoLpPQBtEE9pQz4gjcjHyXkeHQ==",
        "osx-x64": "sha512-GTWqAqUrFgRZbAo2OB3IdzMIb8ilk1dI0QvH/lg8k66joW64BubVRFPq4gLIKybO7CxbOcTHGmdN3aDRI0OYxA==",
        "win-arm64": "sha512-N5EpxtCbCwwp08gka5PNPFDStnGYnVD32oC31/RppGtFZ1AFgldXfgsyq44zkvFAOEAMyqfV+Vw+yyc4EAk/Xg==",
        "win-x64": "sha512-+VR+0hnHuwhgOtwe6ovZLyGgK2hN1AiBMfic7eZ3MmvPqElgoCfQHgxRCR6vJ9T0GqOKUf8Vq8JxwQJbxd8Zjg==",
    },
    "11.0.100": {
        "linux-arm64": "sha512-z6JIuxN3YG6GhgL7W01m+ha3VGFWWTk30ZgvfyFC5t7XbXHEom79q5n4fEarQMPGcqsbV+9/olRJ7+WxQKVa9A==",
        "linux-x64": "sha512-G+ycyi7GibHoAkW4TytTyUQdGqbazPLOsnSQdov/qVlU+lhb0nXe8xBp2HTVQ9m6nmWR/preLb2fNOxcD9AFDA==",
        "osx-arm64": "sha512-bIl44KjySgS2mlOf4p7fDGjjJH5G4kr7SSDuR54s4SVrF/3wYm+INbnHQ3hMCLQOyyWr3Y3Un8mdBA2vHdtN4g==",
        "osx-x64": "sha512-jpyINcTR7Y4wRfGgDlgxsCj7CQFh0ay+tuiyaILLeD/xirBPR4E0v1G1OPK+y7+ZlzfBjxfFaO83+5SpGgPWpQ==",
        "win-arm64": "sha512-gEb5QKcMV0KMCacyyeYYk5rxaVsGy6gPxTbi0tIwOc3J7tMUGTqqI6sgCWSAqp4ibZ9f0WbqQ1cYXzC6MeN/eg==",
        "win-x64": "sha512-XN2RIshIc/CQA4VI6+ikeG5cUKaxuXksosbauC/XSg1/HWzfWefc0l5JA91E83r11+1z7NO8pNDM6Ui1VyRSww==",
    },
}

# The targeting packs each built-in SDK bundles, as nuget.org publishes them: their version and the SRI
# integrity of each nupkg. They hold no RID, so every target platform compiles against the same download.
DOTNET_REF_PACKS = {
    "8.0.428": {
        "version": "8.0.34",
        "Microsoft.AspNetCore.App.Ref": "sha512-U8ra1o/i+Sfb3QF30/f5MKfc7UVymmkhUd67UDxdx2cqZdMrX4mKS7ongx3mbRQmlX1YNnyUaW9IOtje/YTumw==",
        "Microsoft.NETCore.App.Ref": "sha512-QLps42KPNzKF1BPqXDJmCsUlImQbvXOs4J9ZaKJPAOGaH3Js0MCalnq213Hu93+meiiIu1GnajfDJb9EYOkBZg==",
    },
    "9.0.321": {
        "version": "9.0.23",
        "Microsoft.AspNetCore.App.Ref": "sha512-tTUJLRivsRqJGITvyAYp732ZU5byuuaFOx4dbfl8sOpIkCvUckkpjL+occOQmeTVOMo0PIjE18biHqDdewwETg==",
        "Microsoft.NETCore.App.Ref": "sha512-+Ry23+CwUQr6X/qIST4CXk5gqyvHInI/MSX1oqWAF0cwHcxiZN8uJqBYwgD3JytVDw4ToAqkV4G3FwXTe55YwA==",
    },
    "10.0.115": {
        "version": "10.0.15",
        "Microsoft.AspNetCore.App.Ref": "sha512-scmS5owAPL7EYn5egcNtAU4AbuMFmOCkpf26W9m2GRgosPd6bL1KurB4jRADbfc0jOeBjuII6oxK3/EnOUBstA==",
        "Microsoft.NETCore.App.Ref": "sha512-fS+R/OlE7AEqsnQ5FzHYUAR5dw4l3jF4eXpmk8dCCas0BFRd4LNlpzZ4BYcLoOOY3IM7JuEoF/1gwdgr8rfF8Q==",
    },
    "11.0.100": {
        "version": "11.0.0",
        "Microsoft.AspNetCore.App.Ref": "sha512-T9BWMgotaWwAXEEVKvh+5ShetSaGVkGPnb9KTSJn12kOy7fsta1S/l99min5DOeeTdXQnz0M1CwoVwHS1iWBCA==",
        "Microsoft.NETCore.App.Ref": "sha512-ayOUxbNOZF/+5LIvk+x4a1MVWzezfT21L51sUNjrSPXI9hXyy1RhHGvnzzsFCaY2fcT++B7sXjY2mRtf/GFz9A==",
    },
}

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

def _version_key(version):
    return [int(p) for p in version.split(".")]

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

    repository_ctx.download_and_extract(**download_kwargs)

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

# The CA analyzers and their AnalysisLevel configs that dotnet build passes to every .NET project.
filegroup(
    name = "net_analyzers",
    srcs = glob([
        "sdk/*/Sdks/Microsoft.NET.Sdk/analyzers/Microsoft.CodeAnalysis.NetAnalyzers.dll",
        "sdk/*/Sdks/Microsoft.NET.Sdk/analyzers/Microsoft.CodeAnalysis.CSharp.NetAnalyzers.dll",
        "sdk/*/Sdks/Microsoft.NET.Sdk/analyzers/build/config/analysislevel_*_default.globalconfig",
    ], allow_empty = True),
)

filegroup(
    name = "vstest_dll",
    srcs = glob(["sdk/*/vstest.console.dll"]),
)

# vstest.console.dll loads its siblings, its extensions and testhost from its own directory.
filegroup(
    name = "vstest_files",
    srcs = glob([
        "sdk/*/vstest.console*",
        "sdk/*/testhost*",
        "sdk/*/Microsoft.TestPlatform.*",
        "sdk/*/Microsoft.VisualStudio.TestPlatform.*",
        "sdk/*/Microsoft.Extensions.DependencyModel.dll",
        "sdk/*/Microsoft.Extensions.FileSystemGlobbing.dll",
        "sdk/*/Newtonsoft.Json.dll",
        "sdk/*/Extensions/**",
        "sdk/*/*/vstest.console.resources.dll",
        "sdk/*/*/Microsoft.TestPlatform.*.resources.dll",
        "sdk/*/*/Microsoft.VisualStudio.TestPlatform.*.resources.dll",
    ], allow_empty = True),
)

# The packs below serve this SDK's platform as a target until they get repositories of their own.
filegroup(
    name = "ref_pack",
    srcs = glob(["packs/Microsoft.NETCore.App.Ref/*/ref/*/*.dll"]),
)

# The source generators dotnet build runs for every project, such as [GeneratedRegex] and [LibraryImport].
filegroup(
    name = "ref_pack_analyzers",
    srcs = glob(["packs/Microsoft.NETCore.App.Ref/*/analyzers/dotnet/cs/*.dll"], allow_empty = True),
)

filegroup(
    name = "aspnetcore_ref_pack",
    srcs = glob(["packs/Microsoft.AspNetCore.App.Ref/*/ref/*/*.dll"]),
)

# dotnet build leaves the request delegate and configuration binding generators off unless the app is trimmed.
filegroup(
    name = "aspnetcore_ref_pack_analyzers",
    srcs = glob(
        [
            "packs/Microsoft.AspNetCore.App.Ref/*/analyzers/dotnet/cs/*.dll",
            "packs/Microsoft.AspNetCore.App.Ref/*/analyzers/dotnet/roslyn*/cs/*.dll",
        ],
        exclude = [
            "**/Microsoft.AspNetCore.Http.RequestDelegateGenerator.dll",
            "**/Microsoft.Extensions.Configuration.Binder.SourceGeneration.dll",
        ],
        allow_empty = True,
    ),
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

                # Reference assemblies are the same for every RID, so they never come from the target's SDK.
                exec_repo = "dotnet_exec_{}_{}".format(v_slug, exec_p)
                has_ref = version in repository_ctx.attr.ref_pack_versions
                tc_name = "toolchain_{}_{}_{}".format(v_slug, exec_p, target_p)

                lines.append("""csharp_toolchain(
    name = "{impl_name}",
    dotnet_muxer = "@dotnet_exec_{v_slug}_{exec_p}//:dotnet_muxer",
    csc_dll = "@dotnet_exec_{v_slug}_{exec_p}//:csc_dll",
    csc_worker = "@dotnet_exec_{v_slug}_{exec_p}//:csc_worker",
    csc_worker_files = ["@dotnet_exec_{v_slug}_{exec_p}//:csc_worker_files"],
    dotnet_runtime_files = ["@dotnet_exec_{v_slug}_{exec_p}//:dotnet_runtime_files"],
    ref_pack = ["@{ref}//:ref_pack"],
    ref_pack_analyzers = ["@{ref}//:ref_pack_analyzers"],
    aspnetcore_ref_pack = ["@{aspnetcore_ref}//:aspnetcore_ref_pack"],
    aspnetcore_ref_pack_analyzers = ["@{aspnetcore_ref}//:aspnetcore_ref_pack_analyzers"],
    host_pack = "@dotnet_exec_{newest_slug}_{target_p}//:host_pack",
    runtime_pack = ["@dotnet_exec_{v_slug}_{target_p}//:runtime_pack"],
    target_framework = "{tfm}",
    target_rid = "{target_rid}",
    host_rid = "{host_rid}",
    net_analyzers = ["@dotnet_exec_{v_slug}_{exec_p}//:net_analyzers"],
    vstest_dll = "@dotnet_exec_{v_slug}_{exec_p}//:vstest_dll",
    vstest_files = ["@dotnet_exec_{v_slug}_{exec_p}//:vstest_files"],
)
""".format(
                    aspnetcore_ref = "dotnet_aspnetcore_ref_" + v_slug if has_ref else exec_repo,
                    exec_p = exec_p,
                    host_rid = exec_info["rid"],
                    impl_name = impl_name,
                    newest_slug = newest_slug,
                    ref = "dotnet_ref_" + v_slug if has_ref else exec_repo,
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
    repository_ctx.file("defs.bzl", "DEFAULT_TARGET_FRAMEWORK = \"{}\"\n".format(version_to_tfm(default)))

csharp_toolchains_hub = repository_rule(
    doc = "Generates toolchain target declarations for all platform combinations.",
    implementation = _csharp_toolchains_hub_impl,
    attrs = {
        "default_version": attr.string(
            doc = "SDK version that targets with no target_framework build with. Defaults to the newest in dotnet_versions.",
        ),
        "dotnet_versions": attr.string_list(
            default = ["8.0.428", "9.0.321", "10.0.115"],
            doc = "Supported .NET SDK version strings.",
        ),
        "ref_pack_versions": attr.string_list(
            doc = "SDK versions whose targeting packs have the repositories dotnet_ref_<version> and dotnet_aspnetcore_ref_<version>. The others compile against the packs in the exec platform's SDK.",
        ),
    },
)
