"""Unit tests for the SDK version merge, SDK download URLs and targeting pack table of the csharp extension."""

load("@bazel_skylib//lib:unittest.bzl", "asserts", "unittest")
load("//csharp:toolchains.bzl", "DEFAULT_SDK_BASE", "DOTNET_ARTIFACTS", "DOTNET_REF_PACKS", "DOTNET_RUNTIME_PACKS", "PLATFORMS", "bazel_supports_path_mapping", "merge_dotnet_versions", "missing_sdk_hint", "ref_pack_artifact", "sdk_archive_urls")
load("//csharp/private:download.bzl", "download_and_extract")

_DEFAULTS = ["8.0.403", "9.0.200", "10.0.100"]

def _dependency_keeps_root_sdks_impl(ctx):
    env = unittest.begin(ctx)
    asserts.equals(env, _DEFAULTS, merge_dotnet_versions(_DEFAULTS, ["8.0.403", "9.0.200"]))
    asserts.equals(env, _DEFAULTS, merge_dotnet_versions(_DEFAULTS, ["9.0.100", "10.0.101"]))
    return unittest.end(env)

dependency_keeps_root_sdks_test = unittest.make(_dependency_keeps_root_sdks_impl)

def _dependency_adds_missing_framework_impl(ctx):
    env = unittest.begin(ctx)
    asserts.equals(env, ["10.0.100", "8.0.403"], merge_dotnet_versions(["10.0.100"], ["8.0.403"]))
    asserts.equals(env, _DEFAULTS + ["11.0.100"], merge_dotnet_versions(_DEFAULTS, ["11.0.100"]))
    return unittest.end(env)

dependency_adds_missing_framework_test = unittest.make(_dependency_adds_missing_framework_impl)

def _newest_dependency_version_wins_impl(ctx):
    env = unittest.begin(ctx)
    asserts.equals(env, ["10.0.100", "9.0.200"], merge_dotnet_versions(["10.0.100"], ["9.0.200", "9.0.100"]))
    asserts.equals(env, ["10.0.100", "8.0.416", "9.0.300"], merge_dotnet_versions(["10.0.100"], ["9.0.300", "8.0.403", "8.0.416"]))
    return unittest.end(env)

newest_dependency_version_wins_test = unittest.make(_newest_dependency_version_wins_impl)

def _default_sdk_url_impl(ctx):
    env = unittest.begin(ctx)
    asserts.equals(env, "https://builds.dotnet.microsoft.com/dotnet", DEFAULT_SDK_BASE)
    asserts.equals(
        env,
        ["https://builds.dotnet.microsoft.com/dotnet/Sdk/10.0.115/dotnet-sdk-10.0.115-linux-x64.tar.gz"],
        sdk_archive_urls("10.0.115", "linux-x64", "tar.gz"),
    )
    asserts.equals(
        env,
        ["https://builds.dotnet.microsoft.com/dotnet/Sdk/9.0.321/dotnet-sdk-9.0.321-win-arm64.zip"],
        sdk_archive_urls("9.0.321", "win-arm64", "zip"),
    )
    return unittest.end(env)

default_sdk_url_test = unittest.make(_default_sdk_url_impl)

def _mirror_url_comes_first_impl(ctx):
    env = unittest.begin(ctx)
    templates = ["{mirror}/dotnet/Sdk/{version}/{archive}", "{mirror}/sdk/{rid}/{archive}"]
    asserts.equals(
        env,
        [
            "https://a.example/dotnet/Sdk/8.0.428/dotnet-sdk-8.0.428-osx-arm64.tar.gz",
            "https://a.example/sdk/osx-arm64/dotnet-sdk-8.0.428-osx-arm64.tar.gz",
            "https://b.example/dotnet/Sdk/8.0.428/dotnet-sdk-8.0.428-osx-arm64.tar.gz",
            "https://b.example/sdk/osx-arm64/dotnet-sdk-8.0.428-osx-arm64.tar.gz",
            "https://builds.dotnet.microsoft.com/dotnet/Sdk/8.0.428/dotnet-sdk-8.0.428-osx-arm64.tar.gz",
        ],
        sdk_archive_urls("8.0.428", "osx-arm64", "tar.gz", ["https://a.example", "https://b.example"], templates),
    )
    return unittest.end(env)

mirror_url_comes_first_test = unittest.make(_mirror_url_comes_first_impl)

def _mirror_only_without_public_sources_impl(ctx):
    env = unittest.begin(ctx)
    asserts.equals(
        env,
        ["https://a.example/dotnet/Sdk/10.0.115/dotnet-sdk-10.0.115-linux-arm64.tar.gz"],
        sdk_archive_urls(
            "10.0.115",
            "linux-arm64",
            "tar.gz",
            ["https://a.example"],
            ["{mirror}/dotnet/Sdk/{version}/{archive}"],
            use_public_sources = False,
        ),
    )
    asserts.equals(env, [], sdk_archive_urls("10.0.115", "linux-arm64", "tar.gz", use_public_sources = False))
    return unittest.end(env)

mirror_only_without_public_sources_test = unittest.make(_mirror_only_without_public_sources_impl)

def _ref_packs_cover_builtin_sdks_impl(ctx):
    env = unittest.begin(ctx)
    for sdk in DOTNET_ARTIFACTS:
        asserts.true(env, sdk in DOTNET_REF_PACKS, "No targeting packs for SDK " + sdk)
    for sdk, packs in DOTNET_REF_PACKS.items():
        major_minor = ".".join(sdk.split(".")[:2]) + "."
        asserts.true(env, packs["version"].startswith(major_minor), "SDK {} bundles packs {}".format(sdk, packs["version"]))
        for pack in ["Microsoft.NETCore.App.Ref", "Microsoft.AspNetCore.App.Ref", "Microsoft.NET.ILLink.Tasks"]:
            asserts.true(env, packs[pack].startswith("sha512-"), "{} of SDK {} needs a sha512 integrity".format(pack, sdk))
    asserts.equals(
        env,
        ("9.0.2", "microsoft.netcore.app.ref.9.0.2.nupkg", DOTNET_REF_PACKS["9.0.200"]["Microsoft.NETCore.App.Ref"]),
        ref_pack_artifact("9.0.200", "Microsoft.NETCore.App.Ref"),
    )
    custom_pins = {
        "Microsoft.NETCore.App.Ref.8.0.11.nupkg": "sha256-abc",
        "microsoft.aspnetcore.app.ref.8.0.11.nupkg": "sha256-def",
    }
    asserts.equals(
        env,
        ("8.0.11", "microsoft.netcore.app.ref.8.0.11.nupkg", "sha256-abc"),
        ref_pack_artifact("8.0.404", "Microsoft.NETCore.App.Ref", custom_pins),
    )

    # Only trimmed and AOT targets need the ILLink pack, so a custom version may leave it out.
    asserts.equals(env, None, ref_pack_artifact("8.0.404", "Microsoft.NET.ILLink.Tasks", custom_pins, required = False))
    asserts.equals(
        env,
        ("8.0.34", "microsoft.netcore.app.ref.8.0.34.nupkg", DOTNET_REF_PACKS["8.0.428"]["Microsoft.NETCore.App.Ref"]),
        ref_pack_artifact("8.0.428", "Microsoft.NETCore.App.Ref", custom_pins),
    )
    asserts.equals(
        env,
        ("8.0.34", "microsoft.aspnetcore.app.ref.8.0.34.nupkg", DOTNET_REF_PACKS["8.0.428"]["Microsoft.AspNetCore.App.Ref"]),
        ref_pack_artifact("8.0.428", "Microsoft.AspNetCore.App.Ref", custom_pins),
    )
    return unittest.end(env)

ref_packs_cover_builtin_sdks_test = unittest.make(_ref_packs_cover_builtin_sdks_impl)

def _runtime_packs_cover_builtin_sdks_impl(ctx):
    env = unittest.begin(ctx)
    rids = sorted([p["rid"] for p in PLATFORMS.values()])
    for sdk in DOTNET_RUNTIME_PACKS:
        asserts.true(env, sdk in DOTNET_REF_PACKS, "No targeting packs for runtime SDK " + sdk)
    for sdk, packs in DOTNET_RUNTIME_PACKS.items():
        # The runtime an SDK bundles is the version of its targeting packs.
        asserts.equals(env, DOTNET_REF_PACKS[sdk]["version"], packs["version"])
        for kind in ["aspnetcore-runtime", "Microsoft.NETCore.App.Host"]:
            asserts.equals(env, rids, sorted(packs[kind].keys()), "{} of SDK {}".format(kind, sdk))
            for rid, integrity in packs[kind].items():
                asserts.true(env, integrity.startswith("sha512-"), "{} {} of SDK {} needs a sha512 integrity".format(kind, rid, sdk))
    return unittest.end(env)

runtime_packs_cover_builtin_sdks_test = unittest.make(_runtime_packs_cover_builtin_sdks_impl)

def _path_mapping_from_bazel_8_impl(ctx):
    env = unittest.begin(ctx)
    for version in ["7.2.0", "7.7.3"]:
        asserts.false(env, bazel_supports_path_mapping(version), version)
    for version in ["8.0.0", "8.0.0rc1", "9.3.1", "10.0.0-pre.20261201.1", "", "development version"]:
        asserts.true(env, bazel_supports_path_mapping(version), version)
    return unittest.end(env)

path_mapping_from_bazel_8_test = unittest.make(_path_mapping_from_bazel_8_impl)

def _missing_sdk_hint_impl(ctx):
    env = unittest.begin(ctx)
    asserts.equals(
        env,
        "If dotnet_versions of csharp.toolchain in MODULE.bazel has no net11.0 SDK, add \"11.0.101\" to it",
        missing_sdk_hint("net11.0"),
    )
    asserts.equals(
        env,
        "If dotnet_versions of csharp.toolchain in MODULE.bazel has no net7.0 SDK, add its version to it along with its sdk_checksums",
        missing_sdk_hint("net7.0"),
    )
    asserts.equals(
        env,
        "Add its .NET version to dotnet_versions of csharp.toolchain in MODULE.bazel along with its sdk_checksums",
        missing_sdk_hint(""),
    )
    return unittest.end(env)

missing_sdk_hint_test = unittest.make(_missing_sdk_hint_impl)

def _fake_download(failures):
    calls = []

    def download_and_extract(allow_fail = False, **kwargs):
        calls.append((allow_fail, kwargs["url"]))
        return struct(success = len(calls) > failures)

    return struct(download_and_extract = download_and_extract), calls

def _download_retries_impl(ctx):
    env = unittest.begin(ctx)
    fake, calls = _fake_download(0)
    download_and_extract(fake, url = ["u"])
    asserts.equals(env, [(True, ["u"])], calls)

    fake, calls = _fake_download(1)
    download_and_extract(fake, url = ["u"])
    asserts.equals(env, [(True, ["u"]), (True, ["u"])], calls)

    # The last attempt doesn't allow failure, so a download that never works still fails the fetch.
    fake, calls = _fake_download(10)
    download_and_extract(fake, url = ["u"])
    asserts.equals(env, [(True, ["u"]), (True, ["u"]), (False, ["u"])], calls)
    return unittest.end(env)

download_retries_test = unittest.make(_download_retries_impl)

def toolchains_test_suite(name):
    unittest.suite(
        name,
        dependency_keeps_root_sdks_test,
        dependency_adds_missing_framework_test,
        newest_dependency_version_wins_test,
        default_sdk_url_test,
        mirror_url_comes_first_test,
        mirror_only_without_public_sources_test,
        ref_packs_cover_builtin_sdks_test,
        runtime_packs_cover_builtin_sdks_test,
        path_mapping_from_bazel_8_test,
        missing_sdk_hint_test,
        download_retries_test,
    )
