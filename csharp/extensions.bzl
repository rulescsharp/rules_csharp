"""Module extensions for rules_csharp."""

load("//csharp:toolchains.bzl", "DOTNET_ARTIFACTS", "DOTNET_RUNTIME_PACKS", "PLATFORMS", "csharp_toolchains_hub", "dotnet_archive", "merge_dotnet_versions", "ref_pack_artifact", "sdk_archive_urls", "sdk_exec")
load("//csharp/private:nuget_config.bzl", "check_patterns", "mapped_sources", "parse_nuget_config")
load("//csharp/private:nuget_repo.bzl", "nuget_hub_repo", "nuget_package_repo", "package_auth", "package_urls")
load("//csharp/private:nupkg.bzl", "base64_to_hex", "file_url", "hex_to_sri", "sha512_files", "strip_signature")

_COVERLET = "coverlet.console.10.1.0.nupkg"
_VSTEST = "microsoft.testplatform.portable.18.12.0.nupkg"

toolchain_tag = tag_class(
    doc = """Declares .NET SDK versions and where to download them from.

The SDK archives come from `mirror_urls` first, then from Microsoft's download
CDN. The coverage tool, coverlet.console, comes from `{mirror}/""" + _COVERLET + """`
and the test runner of library tests from `{mirror}/""" + _VSTEST + """`
on each mirror first, then from nuget.org. Set `use_public_sources = False` to
download only from the mirrors.

Like dotnet build, every target framework compiles with the newest SDK in
`dotnet_versions`, so a build downloads one SDK for each platform it runs on.
Reference packs always come from their `Microsoft.NETCore.App.Ref` and
`Microsoft.AspNetCore.App.Ref` `.nupkg` packages once per version, never from an
SDK archive, and the analyzers of trimmed and AOT apps from the
`Microsoft.NET.ILLink.Tasks` package of the same version. With
`use_public_sources = False` or a custom version, the target platform's SDK
still supplies its runtime and apphost.
""",
    attrs = {
        "auth_patterns": attr.string_dict(
            doc = "Host to authentication pattern mappings.",
        ),
        "dotnet_versions": attr.string_list(
            default = ["8.0.428", "9.0.321", "10.0.116"],
            doc = """Supported .NET SDK version strings.

rules_csharp knows the checksums of the default versions and of 11.0.101.
Any other version needs its archives in `sdk_checksums`.

The root module's list is the one that counts. A dependency module can add an
SDK for a target framework the root doesn't list, and when several ask for
one, the newest wins. It never replaces the root's SDK for a framework the root
lists, and targets with no `target_framework` keep building with the newest
SDK of the root module.""",
        ),
        "mirror_urls": attr.string_list(
            doc = "Candidate mirror base URL list.",
        ),
        "netrc": attr.label(
            doc = "Authentication netrc configuration file label.",
        ),
        "sdk_checksums": attr.string_dict(
            doc = """Checksum of each SDK archive and targeting pack nupkg, keyed by file name.

This pins any SDK version, including patch releases rules_csharp doesn't know
about, so the download is checked and cached with no network access beyond
the mirror. A value is a hex sha256 or sha512 digest (such as the `hash` that
https://builds.dotnet.microsoft.com/dotnet/release-metadata/<major.minor>/releases.json
lists for an SDK archive) or an SRI value such as `sha256-...`.

```starlark
csharp.toolchain(
    dotnet_versions = ["8.0.404"],
    mirror_urls = ["https://artifacts.example.com/dotnet"],
    sdk_checksums = {
        "dotnet-sdk-8.0.404-linux-x64.tar.gz": "<sha512 from releases.json>",
        "microsoft.netcore.app.ref.8.0.11.nupkg": "<sha256 or SRI>",
        "microsoft.aspnetcore.app.ref.8.0.11.nupkg": "<sha256 or SRI>",
    },
)
```

Each platform a build uses needs its SDK archive here, and each custom SDK
version needs its `microsoft.netcore.app.ref.<pack version>.nupkg` and
`microsoft.aspnetcore.app.ref.<pack version>.nupkg` entries. Trimmed and AOT
targets also need `microsoft.net.illink.tasks.<pack version>.nupkg`.""",
        ),
        "url_templates": attr.string_list(
            default = [
                "{mirror}/dotnet/Sdk/{version}/{archive}",
                "{mirror}/artifactory/dotnet-sdk/{version}/{archive}",
            ],
            doc = "URL templates for mirror expansion.",
        ),
        "use_public_sources": attr.bool(
            default = True,
            doc = """Whether to fall back to Microsoft's download CDN and nuget.org.

When False, the SDK archives, targeting pack `.nupkg` files, coverlet.console
and the test runner come only from `mirror_urls`, and Bazel never contacts a
public host for them. This is the same as a NuGet.Config whose `<packageSources>`
starts with `<clear />`. Mirrors serve each `.nupkg` at `{mirror}/{nupkg}`. The
runtime and apphost an app runs on, which otherwise come from the runtime
archive and the Microsoft.NETCore.App.Host nupkg of the target platform, come
from that platform's SDK archive.
Setting it needs `mirror_urls`. Once any `csharp.toolchain` tag sets it to
False, other tags can't turn it back on.""",
        ),
    },
)

_REF_PACK_BUILD = """load("@rules_csharp//csharp/private:toolchain_impl.bzl", "package_overrides")

package(default_visibility = ["//visibility:public"])

package_overrides(
    name = "package_overrides",
    overrides = {package_overrides},
)

filegroup(
    name = "ref_pack",
    srcs = glob(["packs/Microsoft.NETCore.App.Ref/*/ref/*/*.dll"]),
)

# The source generators dotnet build runs for every project, such as [GeneratedRegex] and [LibraryImport].
filegroup(
    name = "ref_pack_analyzers",
    srcs = glob(["packs/Microsoft.NETCore.App.Ref/*/analyzers/dotnet/cs/*.dll"], allow_empty = True),
)
"""

_ASPNETCORE_REF_PACK_BUILD = """load("@rules_csharp//csharp/private:toolchain_impl.bzl", "package_overrides")

package(default_visibility = ["//visibility:public"])

package_overrides(
    name = "package_overrides",
    overrides = {package_overrides},
)

filegroup(
    name = "aspnetcore_ref_pack",
    srcs = glob(["packs/Microsoft.AspNetCore.App.Ref/*/ref/*/*.dll"]),
)

# All of them, also the generators that compiles leave off unless the target turns them on.
filegroup(
    name = "aspnetcore_ref_pack_analyzers",
    srcs = glob(
        [
            "packs/Microsoft.AspNetCore.App.Ref/*/analyzers/dotnet/cs/*.dll",
            "packs/Microsoft.AspNetCore.App.Ref/*/analyzers/dotnet/roslyn*/cs/*.dll",
        ],
        allow_empty = True,
    ),
)
"""

_ILLINK_PACK = "Microsoft.NET.ILLink.Tasks"

_ILLINK_PACK_BUILD = """package(default_visibility = ["//visibility:public"])

# The analyzers dotnet build passes once trim, AOT or single-file analysis is on.
filegroup(
    name = "trim_analyzers",
    srcs = glob(["packs/Microsoft.NET.ILLink.Tasks/*/analyzers/dotnet/cs/*.dll"], allow_empty = True),
)
"""

def _pack_without_checksum_impl(repository_ctx):
    repository_ctx.file("BUILD.bazel", repository_ctx.attr.build_file_content)

# The repository of a pack that no checksum pins, with its targets left empty.
_pack_without_checksum = repository_rule(
    implementation = _pack_without_checksum_impl,
    attrs = {"build_file_content": attr.string(mandatory = True)},
)

# The same targets as the SDK's, with the dotnet of the target platform that the app directory carries.
_RUNTIME_BUILD = """package(default_visibility = ["//visibility:public"])

exports_files(["{dotnet_bin}"])

filegroup(
    name = "dotnet_muxer",
    srcs = ["{dotnet_bin}"],
)

filegroup(
    name = "runtime_pack",
    srcs = glob([
        "shared/Microsoft.NETCore.App/**",
        "shared/Microsoft.AspNetCore.App/**",
        "host/fxr/**",
    ]),
)
"""

_APPHOST_BUILD = """package(default_visibility = ["//visibility:public"])

filegroup(
    name = "host_pack",
    srcs = ["runtimes/{rid}/native/{apphost_name}"],
)
"""

_SDK_TARGETS = [
    "aspnetcore_ref_pack",
    "aspnetcore_ref_pack_analyzers",
    "code_style_analyzers",
    "csc_dll",
    "csc_worker",
    "csc_worker_files",
    "dotnet_muxer",
    "dotnet_runtime_files",
    "host_model",
    "host_pack",
    "net_analyzers",
    "razor_generator",
    "ref_pack",
    "ref_pack_analyzers",
    "runtime_pack",
    "sdk_files",
    "trim_analyzers",
    "web_analyzers",
]

def _sdk_alias_impl(repository_ctx):
    names = [repository_ctx.attr.dotnet_bin] + _SDK_TARGETS
    slug = repository_ctx.attr.version_slug
    repos = {n: "dotnet_ref_" + slug for n in ["ref_pack", "ref_pack_analyzers"]}
    repos.update({n: "dotnet_aspnetcore_ref_" + slug for n in ["aspnetcore_ref_pack", "aspnetcore_ref_pack_analyzers"]})
    repos["trim_analyzers"] = "dotnet_illink_" + slug
    repository_ctx.file("BUILD.bazel", "".join([
        'alias(name = "{0}", actual = "@{1}//:{0}", visibility = ["//visibility:public"])\n'.format(n, repos.get(n, repository_ctx.attr.exec_repo))
        for n in names
    ]))

# dotnet_sdk_<version>_<platform> was the SDK repository's name before the exec tools got dotnet_exec_*.
_sdk_alias = repository_rule(
    implementation = _sdk_alias_impl,
    attrs = {
        "dotnet_bin": attr.string(mandatory = True),
        "exec_repo": attr.string(mandatory = True),
        "version_slug": attr.string(mandatory = True),
    },
)

def _csharp_impl(module_ctx):
    root_versions = ["8.0.428", "9.0.321", "10.0.116"]
    dep_versions = []
    mirror_urls = []
    url_templates = [
        "{mirror}/dotnet/Sdk/{version}/{archive}",
        "{mirror}/artifactory/dotnet-sdk/{version}/{archive}",
    ]
    netrc = None
    auth_patterns = {}
    sdk_checksums = {}
    use_public_sources = True

    # The root module's tags win over its dependencies' tags.
    tags = [t for mod in module_ctx.modules if not mod.is_root for t in mod.tags.toolchain]
    tags += [t for mod in module_ctx.modules if mod.is_root for t in mod.tags.toolchain]
    for mod in module_ctx.modules:
        for tag in mod.tags.toolchain:
            if not mod.is_root:
                dep_versions += tag.dotnet_versions
            elif tag.dotnet_versions:
                root_versions = tag.dotnet_versions
    dotnet_versions = merge_dotnet_versions(root_versions, dep_versions)
    for tag in tags:
        if tag.mirror_urls:
            mirror_urls = tag.mirror_urls
        if tag.url_templates:
            url_templates = tag.url_templates
        if tag.netrc:
            netrc = tag.netrc
        if tag.auth_patterns:
            auth_patterns = tag.auth_patterns
        sdk_checksums.update(tag.sdk_checksums)

        # Once any tag turns public sources off they stay off, so another tag can't quietly turn them back on.
        use_public_sources = use_public_sources and tag.use_public_sources

    if not use_public_sources and not mirror_urls:
        fail("csharp.toolchain sets use_public_sources = False, so it needs mirror_urls to download the SDK from.")
    mirrors = [m[:-1] if m.endswith("/") else m for m in mirror_urls]

    for version in dotnet_versions:
        v_slug = version.replace(".", "_")
        for p_name, p_info in PLATFORMS.items():
            rid = p_info["rid"]
            ext = p_info["archive_ext"]
            archive = "dotnet-sdk-{}-{}.{}".format(version, rid, ext)

            candidate_urls = sdk_archive_urls(version, rid, ext, mirrors, url_templates, use_public_sources)

            if archive in sdk_checksums:
                integrity = hex_to_sri(sdk_checksums[archive])
            else:
                integrity = DOTNET_ARTIFACTS.get(version, {}).get(rid, "")

            exec_name = "dotnet_exec_{}_{}".format(v_slug, p_name)
            sdk_exec(
                name = exec_name,
                archive_ext = ext,
                auth_patterns = auth_patterns,
                dotnet_version = version,
                integrity = integrity,
                netrc = netrc,
                platform = p_name,
                rid = rid,
                urls = candidate_urls,
            )
            _sdk_alias(
                name = "dotnet_sdk_{}_{}".format(v_slug, p_name),
                dotnet_bin = "dotnet.exe" if "win" in rid else "dotnet",
                exec_repo = exec_name,
                version_slug = v_slug,
            )

    # The targeting packs and the ILLink pack of the same version are the same for every RID, so each version gets one
    # nupkg repository that every toolchain shares, never an SDK archive.
    for version in dotnet_versions:
        v_slug = version.replace(".", "_")
        for name, pack, build in [
            ("dotnet_ref_" + v_slug, "Microsoft.NETCore.App.Ref", _REF_PACK_BUILD),
            ("dotnet_aspnetcore_ref_" + v_slug, "Microsoft.AspNetCore.App.Ref", _ASPNETCORE_REF_PACK_BUILD),
            ("dotnet_illink_" + v_slug, _ILLINK_PACK, _ILLINK_PACK_BUILD),
        ]:
            # Only trimmed and AOT targets need the ILLink pack, so a version that sdk_checksums pins may leave it out.
            artifact = ref_pack_artifact(version, pack, sdk_checksums, required = pack != _ILLINK_PACK)
            if not artifact:
                _pack_without_checksum(name = name, build_file_content = build)
                continue
            pack_version, nupkg, digest = artifact
            urls = [base + "/" + nupkg for base in mirrors]
            if use_public_sources:
                urls.append("https://api.nuget.org/v3-flatcontainer/{}/{}/{}".format(pack.lower(), pack_version.lower(), nupkg))

            # Laid out like the packs/ directory of an SDK.
            dotnet_archive(
                name = name,
                add_prefix = "packs/{}/{}".format(pack, pack_version),
                auth_patterns = auth_patterns,
                build_file_content = build,
                integrity = hex_to_sri(digest),
                netrc = netrc,
                type = "zip",
                urls = urls,
            )

    # The runtime and apphost of each target platform, so a cross build needs no SDK of the platform it targets.
    runtime_versions = [v for v in dotnet_versions if v in DOTNET_RUNTIME_PACKS] if use_public_sources else []
    for version in runtime_versions:
        v_slug = version.replace(".", "_")
        packs = DOTNET_RUNTIME_PACKS[version]
        for p_name, p_info in PLATFORMS.items():
            rid = p_info["rid"]
            archive = "aspnetcore-runtime-{}-{}.{}".format(packs["version"], rid, p_info["archive_ext"])
            path = "dotnet/aspnetcore/Runtime/{}/{}".format(packs["version"], archive)
            dotnet_archive(
                name = "dotnet_runtime_{}_{}".format(v_slug, p_name),
                auth_patterns = auth_patterns,
                build_file_content = _RUNTIME_BUILD.format(dotnet_bin = "dotnet.exe" if "win" in rid else "dotnet"),
                integrity = packs["aspnetcore-runtime"][rid],
                netrc = netrc,
                urls = [base + "/" + path for base in mirrors] + ["https://builds.dotnet.microsoft.com/" + path],
            )
            nupkg = "microsoft.netcore.app.host.{}.{}.nupkg".format(rid, packs["version"])
            dotnet_archive(
                name = "dotnet_apphost_{}_{}".format(v_slug, p_name),
                auth_patterns = auth_patterns,
                build_file_content = _APPHOST_BUILD.format(apphost_name = p_info["apphost_name"], rid = rid),
                integrity = packs["Microsoft.NETCore.App.Host"][rid],
                netrc = netrc,
                type = "zip",
                urls = [base + "/" + nupkg for base in mirrors] + [
                    "https://api.nuget.org/v3-flatcontainer/microsoft.netcore.app.host.{}/{}/{}".format(rid, packs["version"], nupkg),
                ],
            )

    coverlet_urls = [base + "/" + _COVERLET for base in mirrors]
    if use_public_sources:
        coverlet_urls.append("https://api.nuget.org/v3-flatcontainer/coverlet.console/10.1.0/" + _COVERLET)
    dotnet_archive(
        name = "csharp_coverlet",
        auth_patterns = auth_patterns,
        build_file_content = """filegroup(
    name = "files",
    srcs = glob(["tools/net8.0/any/**"]),
    visibility = ["//visibility:public"],
)
""",
        integrity = "sha256-sB6Yzq2Yp4iHRbXypIxOcdS1Ny5scOdRuBzIzPSvCnY=",
        netrc = netrc,
        type = "zip",
        urls = coverlet_urls,
    )

    # vstest.console for net8.0 rolls forward to the newest runtime, so one package runs the library
    # tests of every target framework on that test's own runtime.
    vstest_urls = [base + "/" + _VSTEST for base in mirrors]
    if use_public_sources:
        vstest_urls.append("https://api.nuget.org/v3-flatcontainer/microsoft.testplatform.portable/18.12.0/" + _VSTEST)
    dotnet_archive(
        name = "csharp_vstest",
        auth_patterns = auth_patterns,
        build_file_content = """filegroup(
    name = "vstest_dll",
    srcs = ["tools/net8.0/vstest.console.dll"],
    visibility = ["//visibility:public"],
)

# vstest.console.dll loads its siblings and extensions from its own directory.
filegroup(
    name = "vstest_files",
    srcs = glob(
        ["tools/net8.0/**"],
        exclude = ["tools/net8.0/TestHostNetFramework/**"],
    ),
    visibility = ["//visibility:public"],
)
""",
        integrity = "sha256-LE9ZaMOA+01VkoSkd/gLqZC2xxWqyBKe7KO/zeDqqy8=",
        netrc = netrc,
        type = "zip",
        urls = vstest_urls,
    )

    default_version = max(root_versions, key = lambda v: [int(p) for p in v.split(".")])
    csharp_toolchains_hub(
        name = "dotnet_toolchains",
        default_version = default_version,
        dotnet_versions = dotnet_versions,
        runtime_versions = runtime_versions,
    )
    csharp_toolchains_hub(
        name = "csharp_toolchains",
        default_version = default_version,
        dotnet_versions = dotnet_versions,
        runtime_versions = runtime_versions,
    )

    # The repos follow from the tags and the checksums in this module alone, so they stay out of MODULE.bazel.lock.
    return module_ctx.extension_metadata(reproducible = True)

csharp = module_extension(
    doc = "Configures .NET toolchain SDK and runtime pack repositories.",
    implementation = _csharp_impl,
    tag_classes = {
        "toolchain": toolchain_tag,
    },
)

from_lock_tag = tag_class(
    doc = """Configures NuGet package resolution from lockfile definitions.

Takes a `packages.lock.json` exactly as `dotnet restore` writes it with
`RestorePackagesWithLockFile` set. The extension downloads each package once
and checks it against its `contentHash`, so a package that does not match its
lock entry fails. For a signed package, which includes every package on
nuget.org, the hash covers the package without its signature, the same way
NuGet checks it. The extension then pins the sha256 of each downloaded file,
which MODULE.bazel.lock records. Later fetches check that sha256 and are
served from the repository cache. On Bazel 8.5 and later the pins also hold
when `packages.lock.json` changes, so only new packages need the network.
A repo that uses Central Package Management works as is, since the lock already
holds every resolved version.

Packages come from `local_package_dirs` first, then `feeds` (or the sources
in `nuget_config`), then nuget.org. Set `use_public_sources = False` to
download only from those directories and feeds.
A `<packageSourceMapping>` in `nuget_config` narrows the sources each package
comes from, as described under `nuget_config`.

Each package target picks its `ref/`, `lib/` and `runtimes/<rid>/lib/` folder
for the `target_framework` of the target that depends on it, like restore
does. A `net8.0` target gets `lib/net8.0` even when the package also ships
`lib/net10.0`. Analyzers come from the highest `roslynX.Y` folder. When the
package's own `.targets` remove its analyzers unless a property is `true`,
like `EnableConfigurationBindingGenerator`, they are left out.

A package whose `contentHash` is empty can't be checked. With public sources on, the extension
warns and downloads it unverified. With them off, it fails.

Feeds must use https or local directories. Bazel does not download over plain
http without a known checksum.

When the root module has a tag for a hub, only the root's tags choose that
hub's sources and credentials. Tags from other modules only add packages.
""",
    attrs = {
        "auth_patterns": attr.string_dict(
            doc = "Host to authentication pattern mappings.",
        ),
        "directory_packages_props": attr.label(
            doc = "Deprecated and ignored. Remove it, a later release drops it.",
        ),
        "feeds": attr.string_list(
            doc = """Package feed URLs, tried in order. Each is a v3 feed's `index.json`, the
same URL a NuGet.Config `<add>` uses, or the package base URL that `index.json`
lists as `PackageBaseAddress/3.0.0`. A local folder feed is an absolute path or
a `file://` URL.""",
        ),
        "local_package_dirs": attr.string_list(
            doc = "Local filesystem package directory paths.",
        ),
        "name": attr.string(
            default = "nuget",
            doc = """Hub repository name. `use_repo` it to get `@<name>//:<package id>`.

Each name is its own hub with its own packages, sources and settings, and its
package repos are named `<name>_<package id>`. So a library module can keep
its own NuGet packages under its own name without touching the root's
`@nuget`, and two hubs can pin different versions of one package. Tags with
the same name, from any module, share one hub. When the root module uses the
hub, only its tags set the sources.""",
        ),
        "netrc": attr.label(
            doc = "Authentication netrc configuration file label.",
        ),
        "nuget_config": attr.label(
            doc = """Path to a NuGet.Config XML file. Its `<packageSources>` replace `feeds`,
and a `<clear />` in them turns public sources off.

A `<packageSourceMapping>` limits each package to the sources whose
`<package pattern>` matches it best, like restore does. An exact id beats any
`Prefix.*` pattern, a longer prefix beats a shorter one and `*` comes last. If
the best pattern is on several sources, any of them may serve the package. A
package that no pattern matches fails. With public sources on, nuget.org is the
source with key `nuget.org`, so map packages to it or add it to
`<packageSources>` under another key. `local_package_dirs` are not mapped and
are still tried first.""",
        ),
        "packages_lock_json": attr.label(
            doc = """Path to packages.lock.json lockfile written by `dotnet restore`.

The `Project` entries a `ProjectReference` adds are skipped, since that project
is built from source. Give it a `csharp_library` target and depend on that.""",
            mandatory = True,
        ),
        "use_public_sources": attr.bool(
            default = True,
            doc = """Whether to fall back to nuget.org after the directories and feeds.

When False, packages come only from `local_package_dirs`, `feeds` and the
sources in `nuget_config`, so Bazel never contacts nuget.org for them, and a
package with an empty `contentHash` fails instead of downloading unverified.
A `nuget_config` whose `<packageSources>` has `<clear />` turns this off too,
as it does for `dotnet restore`. Setting it needs at least one directory or
feed. Once any tag that sets the hub's sources turns it off, other tags of
that hub can't turn it back on.""",
        ),
    },
)

def _sanitize_name(name):
    return name.replace(".", "_").replace("-", "_").lower()

def _is_absolute(path):
    return path.startswith("/") or path.startswith("\\") or (len(path) > 2 and path[1] == ":" and path[2] in "/\\")

def _feed_url(feed, config_dir = None):
    """Returns feed as a URL, turning a local folder path into a file:// URL.

    A relative path resolves against config_dir, the NuGet.Config's folder, as
    NuGet does. Without one it fails.
    """
    if "://" in feed:
        return feed
    if not _is_absolute(feed):
        if config_dir == None:
            fail("Feed \"{}\" is a relative path. Use an absolute path or a file:// URL.".format(feed))
        if feed.startswith("./") or feed.startswith(".\\"):
            feed = feed[2:]
        feed = str(config_dir) + "/" + feed
    return file_url(feed)

def _package_base(module_ctx, feed, index, netrc, auth_patterns, known, facts):
    """Returns the PackageBaseAddress/3.0.0 a v3 index.json lists, or feed as it is.

    index.json has no checksum to cache it by, so when it can't be downloaded,
    like with downloads disabled, the base an earlier run found is used.
    """
    url = feed.rstrip("/")
    if not url.endswith("/index.json") or url.lower() == "https://api.nuget.org/v3/index.json":
        return feed
    output = "feeds/{}/index.json".format(index)
    result = module_ctx.download(
        url = url,
        output = output,
        auth = package_auth(module_ctx, netrc, [url], auth_patterns),
        allow_fail = url in known,
    )
    if not result.success:
        facts[url] = known[url]
        return known[url]
    service_index = json.decode(module_ctx.read(output), default = None)
    if type(service_index) != "dict":
        fail("{} is not a v3 service index.".format(url))
    for resource in service_index.get("resources", []):
        types = resource.get("@type", [])
        if type(types) == "string":
            types = [types]
        if "PackageBaseAddress/3.0.0" in types and resource.get("@id"):
            facts[url] = resource["@id"]
            return resource["@id"]
    fail("{} lists no PackageBaseAddress/3.0.0 resource, so packages can't be downloaded from it.".format(url))

def _pin_packages(module_ctx, packages, sources, local_dirs, netrc, auth_patterns, known, facts):
    """Checks each package against its contentHash and returns its sha256 by id.

    For a signed package, and every package on nuget.org is signed, the
    contentHash covers the zip without its .signature.p7s entry, not the file
    (https://learn.microsoft.com/en-us/nuget/reference/signed-packages-reference).
    Bazel can only check and cache a download by the hash of the file. So
    download each package once here, check it, and pin the file's sha256 on the
    package repo. MODULE.bazel.lock records the pin, so later fetches are
    checked by Bazel and served from the repository cache. The pins also go in
    the extension's facts, keyed by id, version and contentHash, so the next
    run asks the repository cache before the network.
    """
    pending = []
    for pkg_id, info in packages.items():
        src = sources[pkg_id]
        if not info["content_hash"]:
            if not src.use_public_sources:
                fail("{} {} has an empty contentHash in packages.lock.json. Run `dotnet restore --use-lock-file` to fill it in.".format(pkg_id, info["version"]))

            # buildifier: disable=print
            print("WARNING: {} {} has an empty contentHash in packages.lock.json, so it is downloaded unverified. Run `dotnet restore --use-lock-file` to fill it in.".format(pkg_id, info["version"]))
            continue
        key = "/".join([pkg_id.lower(), info["version"].lower(), info["content_hash"]])
        urls = package_urls(pkg_id, info["version"], src.feeds, local_dirs, src.use_public_sources)
        output = "nupkg/{}.{}.nupkg".format(pkg_id, info["version"])
        auth = package_auth(module_ctx, netrc, urls, auth_patterns)
        pending.append(struct(
            pkg_id = pkg_id,
            info = info,
            key = key,
            urls = urls,
            auth = auth,
            output = output,
            download = module_ctx.download(
                url = urls,
                output = output,
                sha256 = known.get(key, ""),
                # The repository cache serves a pinned file whatever the URL.
                # Keying it on the sources keeps a pin from another feed out.
                canonical_id = " ".join(urls),
                auth = auth,
                allow_fail = key in known,
                block = False,
            ),
        ))

    hashed = []
    sha256 = {}
    for p in pending:
        result = p.download.wait()
        if not result.success:
            # The contentHash leaves out the signature, so another feed can
            # serve the same package as a different file.
            result = module_ctx.download(
                url = p.urls,
                output = p.output,
                canonical_id = " ".join(p.urls),
                auth = p.auth,
            )
        sha256[p.pkg_id] = result.sha256
        facts[p.key] = result.sha256
        data = module_ctx.read(p.output)
        stripped = strip_signature(data)
        path = p.output
        if len(stripped) != len(data):
            path = p.output + ".stripped"
            module_ctx.file(path, stripped, executable = False, legacy_utf8 = False)
        hashed.append(module_ctx.path(path))

    for p, actual in zip(pending, sha512_files(module_ctx, hashed)):
        if actual != base64_to_hex(p.info["content_hash"]):
            fail("{} {}: the downloaded package does not match its contentHash in packages.lock.json".format(
                p.pkg_id,
                p.info["version"],
            ))
    return sha256

def _nuget_impl(module_ctx):
    # Each hub name is its own package set, so modules that pick different
    # names never share or override each other's packages and sources.
    hubs = {}
    for mod in module_ctx.modules:
        for tag in mod.tags.from_lock:
            hubs.setdefault(tag.name or "nuget", []).append((mod, tag))

    # Facts are new in Bazel 8.5. Older versions download each package again
    # whenever the extension runs.
    known = getattr(module_ctx, "facts", {})
    facts = {}
    for hub_name, tags in hubs.items():
        _nuget_hub(module_ctx, hub_name, tags, known, facts)

    # With facts the downloads they record never run again, so only the facts stay in MODULE.bazel.lock.
    if hasattr(module_ctx, "facts"):
        return module_ctx.extension_metadata(facts = facts, reproducible = True)
    return None

def _nuget_hub(module_ctx, hub_name, tags, known, facts):
    packages = {}

    # NuGet ids are case-insensitive. The first locked id of a package names its targets.
    canonical_ids = {}

    # (module, package) -> {lock label: versions that lock pins}
    locked = {}
    feeds = []
    local_dirs = []
    netrc = None
    auth_patterns = {}
    use_public_sources = True

    # Source keys of the feeds and the <packageSourceMapping> of the
    # nuget_config they came from, or None when there is no mapping.
    feed_keys = []
    mapping = None
    config = None

    # A dependency must never redirect or break the root's fetch, so when the
    # root uses the hub only its tags pick the sources. Other tags add packages.
    has_root = any([mod.is_root for mod, _tag in tags])

    for mod, tag in tags:
        if mod.is_root or not has_root:
            # Once any tag or <clear /> turns public sources off they stay off.
            use_public_sources = use_public_sources and tag.use_public_sources
            if tag.feeds:
                feeds = [_feed_url(feed) for feed in tag.feeds]
                feed_keys = []
                mapping = None
            if tag.local_package_dirs:
                local_dirs = list(tag.local_package_dirs)
            if tag.netrc:
                netrc = tag.netrc
            if tag.auth_patterns:
                auth_patterns = tag.auth_patterns

            if tag.nuget_config:
                xml_content = module_ctx.read(tag.nuget_config)
                parsed = parse_nuget_config(xml_content)
                if parsed.sources:
                    config_dir = module_ctx.path(tag.nuget_config).dirname
                    feeds = [_feed_url(value, config_dir) for _key, value in parsed.sources]
                    feed_keys = [key for key, _value in parsed.sources]
                if parsed.cleared:
                    use_public_sources = False
                if parsed.mapping != None:
                    if not parsed.sources:
                        fail("{} has a <packageSourceMapping> but no <packageSources> to map packages to.".format(tag.nuget_config))
                    check_patterns(parsed.mapping, tag.nuget_config)
                    mapping = parsed.mapping
                    config = tag.nuget_config
                elif parsed.sources:
                    mapping = None

        content = module_ctx.read(tag.packages_lock_json)
        data = json.decode(content)

        dependencies = data.get("dependencies", {})
        for _framework, fw_pkgs in dependencies.items():
            for pkg_id, pkg_info in fw_pkgs.items():
                # A ProjectReference shows up as a Project entry. It is built
                # from source, and its packages have entries of their own.
                if pkg_info.get("type") == "Project":
                    continue
                pkg_id = canonical_ids.setdefault(pkg_id.lower(), pkg_id)
                resolved = pkg_info.get("resolved", "")
                content_hash = pkg_info.get("contentHash", "")
                dep_dict = pkg_info.get("dependencies", {})

                # A hub holds one version of each package, so two locks of one
                # module that pin different versions would silently build one
                # of them against a version it never restored.
                lock_label = str(tag.packages_lock_json)
                by_lock = locked.setdefault((mod.name, pkg_id), {})
                for other, versions in by_lock.items():
                    if other != lock_label and resolved not in versions:
                        msg = "{} is locked at {} in {} but at {} in {}. nuget.from_lock(name = \"{}\") holds one version of each package, so align the versions or give the locks separate hub names.".format(pkg_id, resolved, lock_label, versions[0], other, hub_name)
                        if mod.is_root:
                            fail(msg)
                        print(msg)  # buildifier: disable=print
                by_lock.setdefault(lock_label, [])
                if resolved not in by_lock[lock_label]:
                    by_lock[lock_label].append(resolved)

                if pkg_id not in packages:
                    packages[pkg_id] = {
                        "content_hash": content_hash,
                        "dependencies": list(dep_dict.keys()),
                        "version": resolved,
                    }
                else:
                    existing_deps = packages[pkg_id]["dependencies"]
                    for d in dep_dict.keys():
                        if d not in existing_deps:
                            existing_deps.append(d)

    if not use_public_sources and not feeds and not local_dirs:
        fail("nuget.from_lock(name = \"{}\") has public sources off (use_public_sources = False or <clear /> in nuget_config), so it needs local_package_dirs, feeds or a nuget_config with sources.".format(hub_name))
    feeds = [_package_base(module_ctx, feed, i, netrc, auth_patterns, known, facts) for i, feed in enumerate(feeds)]
    sources = _package_sources(packages, feeds, feed_keys, mapping, config, use_public_sources)
    sha256 = _pin_packages(module_ctx, packages, sources, local_dirs, netrc, auth_patterns, known, facts)

    hub_packages = {}
    for pkg_id, info in packages.items():
        repo_name = hub_name + "_" + _sanitize_name(pkg_id)
        hub_packages[pkg_id] = repo_name
        nuget_package_repo(
            name = repo_name,
            auth_patterns = auth_patterns,
            dependencies = [canonical_ids.get(d.lower(), d) for d in info["dependencies"]],
            feeds = sources[pkg_id].feeds,
            hub = hub_name,
            local_package_dirs = local_dirs,
            netrc = netrc,
            package_id = pkg_id,
            sha256 = sha256.get(pkg_id, ""),
            use_public_sources = sources[pkg_id].use_public_sources,
            version = info["version"],
        )

    nuget_hub_repo(
        name = hub_name,
        packages = hub_packages,
    )

def _package_sources(packages, feeds, feed_keys, mapping, config, use_public_sources):
    """Returns the feeds and public source setting of each package by id.

    Without a <packageSourceMapping> every package may come from every source.
    With one, like restore, a package comes only from the sources whose pattern
    matches it best, and a package that no pattern matches fails. nuget.org,
    when public sources are on, is the source with key "nuget.org", as in the
    NuGet.Config that dotnet writes for each user.
    """
    if mapping == None:
        everywhere = struct(feeds = feeds, use_public_sources = use_public_sources)
        return {pkg_id: everywhere for pkg_id in packages}

    by_key = {}
    for key, feed in zip(feed_keys, feeds):
        by_key.setdefault(key, []).append(feed)
    keys = list(feed_keys)
    public_key = None
    if use_public_sources and "nuget.org" not in [k.lower() for k in keys]:
        public_key = "nuget.org"
        keys.append(public_key)

    sources = {}
    for pkg_id in packages:
        matched = mapped_sources(pkg_id, mapping, keys)
        if not matched:
            fail("{} matches no package pattern in the <packageSourceMapping> of {}, so it has no source to come from. Its patterns are: {}. Add a pattern that matches it, as dotnet restore needs one too.".format(
                pkg_id,
                config,
                ", ".join(["{} {}".format(k, mapping[k]) for k in sorted(mapping.keys())]),
            ))
        pkg_feeds = []
        for key in matched:
            for feed in by_key.get(key, []):
                if feed not in pkg_feeds:
                    pkg_feeds.append(feed)
        sources[pkg_id] = struct(feeds = pkg_feeds, use_public_sources = public_key in matched)
    return sources

nuget = module_extension(
    doc = "Resolves and downloads external NuGet packages from lockfile definitions.",
    implementation = _nuget_impl,
    tag_classes = {
        "from_lock": from_lock_tag,
    },
)
