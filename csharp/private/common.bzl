"""Defines common constants and utility definitions for compilation rules."""

load("@bazel_skylib//rules:common_settings.bzl", "BuildSettingInfo")
load("//csharp:toolchains.bzl", "DOTNET_ARTIFACTS", "version_to_tfm")

CS_EXTENSION = ".cs"
DLL_EXTENSION = ".dll"
PDB_EXTENSION = ".pdb"
REFOUT_EXTENSION = ".ref.dll"

TARGET_FRAMEWORKS = list({version_to_tfm(v): None for v in DOTNET_ARTIFACTS}.keys())

TARGET_FRAMEWORK_DOC = """Target framework moniker, one of {}. Picks the SDK, reference pack, and runtime the target \
builds and runs against, so its .NET version must be listed in `dotnet_versions` of `csharp.toolchain`. When unset, the \
target uses the framework of the target that depends on it, or the newest version in the root module's `dotnet_versions` when built directly. \
A dependency can't target a newer framework than the target that uses it.""".format(", ".join(TARGET_FRAMEWORKS))

_TFM_FLAG = str(Label("//csharp/settings:target_framework"))

def _target_framework_transition_impl(settings, attr):
    return {_TFM_FLAG: attr.target_framework or settings[_TFM_FLAG]}

# Selects the toolchain for the target's framework. Targets that leave it unset follow their dependent.
target_framework_transition = transition(
    implementation = _target_framework_transition_impl,
    inputs = [_TFM_FLAG],
    outputs = [_TFM_FLAG],
)

_TOOLCHAIN_TYPE = "@rules_csharp//csharp:toolchain_type"

# Optional so a target with no SDK for its framework fails with a message that says what to change.
CSHARP_TOOLCHAIN = config_common.toolchain_type(_TOOLCHAIN_TYPE, mandatory = False)

# The effective framework for csharp_toolchain(), since a target can inherit it from its dependent.
TARGET_FRAMEWORK_FLAG_ATTR = attr.label(default = Label("//csharp/settings:target_framework"))

def csharp_toolchain(ctx):
    """Returns the CSharpToolchainInfo of the target's framework, or fails naming that framework.

    Args:
      ctx: rule context of a rule with CSHARP_TOOLCHAIN and a _target_framework_flag TARGET_FRAMEWORK_FLAG_ATTR.

    Returns:
      The CSharpToolchainInfo.
    """
    toolchain = ctx.toolchains[_TOOLCHAIN_TYPE]
    if toolchain:
        return toolchain.csharp_info
    tfm = ctx.attr._target_framework_flag[BuildSettingInfo].value
    fail("""{} has no .NET SDK for target_framework {} on this platform. Add its .NET version to \
csharp.toolchain(dotnet_versions = [...]) in MODULE.bazel, or see why no SDK matches the platform with \
--toolchain_resolution_debug=@rules_csharp//csharp:toolchain_type.""".format(
        ctx.label,
        tfm or "\"\"",
    ))
