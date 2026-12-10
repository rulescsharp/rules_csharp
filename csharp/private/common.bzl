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
A library left unset that a dependent builds for a framework other than that default writes its outputs to `<name>_<framework>/`, like `bin/<framework>` \
in dotnet build, so one app can use it built for two frameworks. So a binary pinned to another framework, or `--//csharp/settings:target_framework`, \
moves the libraries it builds under `<name>_<framework>/`. An app that gets a library built for two frameworks compiles against, loads and \
stages the copy built for its own framework, else the first in dependency order. A dependency can't target a newer framework than the \
target that uses it.""".format(", ".join(TARGET_FRAMEWORKS))

_BASE64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

# Bazel strings hold UTF-8 text one byte per character, so this table finds the byte of each character from 32 up.
_BYTES = (
    " !\"#$%&'()*+,-./0123456789:;<=>?@ABCDEFGHIJKLMNOPQRSTUVWXYZ[\\]^_`abcdefghijklmnopqrstuvwxyz{|}~\177" +
    "\200\201\202\203\204\205\206\207\210\211\212\213\214\215\216\217\220\221\222\223\224\225\226\227\230\231\232\233\234\235\236\237" +
    "\240\241\242\243\244\245\246\247\250\251\252\253\254\255\256\257\260\261\262\263\264\265\266\267\270\271\272\273\274\275\276\277" +
    "\300\301\302\303\304\305\306\307\310\311\312\313\314\315\316\317\320\321\322\323\324\325\326\327\330\331\332\333\334\335\336\337" +
    "\340\341\342\343\344\345\346\347\350\351\352\353\354\355\356\357\360\361\362\363\364\365\366\367\370\371\372\373\374\375\376\377"
)

def base64(text):
    """Returns the standard padded base64 encoding of the UTF-8 bytes of text."""
    data = []
    for c in text.elems():
        i = _BYTES.find(c)
        if i < 0:
            fail("can't base64 encode the control character in %r" % text)
        data.append(i + 32)
    out = []
    for i in range(0, len(data), 3):
        chunk = data[i:i + 3]
        n = 0
        for j in range(3):
            n = n * 256 + (chunk[j] if j < len(chunk) else 0)
        out.append("".join([_BASE64[(n >> k) & 63] for k in (18, 12, 6, 0)][:len(chunk) + 1]) + "=" * (3 - len(chunk)))
    return "".join(out)

_TFM_FLAG = str(Label("//csharp/settings:target_framework"))

def assembly_copies(assemblies, target_framework):
    """Picks one copy of each library built for more than one framework in a build.

    Like dotnet build, the copy built for target_framework wins, else the first in dependency order.
    The compile references, the app dir, the runfiles tree and the pdbs all follow this one choice,
    so an app loads the copy it compiled against.

    Args:
      assemblies: preorder depset of the structs in CSharpInfo.transitive_assemblies.
      target_framework: framework of the target that uses them.

    Returns:
      struct with `kept`, a dict from the owner Label and dll name to the kept struct, and `dropped`,
      a dict whose keys are the dll, pdb and reference Files of every other copy.
    """
    copies = assemblies.to_list()

    # Both copies have the same owner. Two targets with one dll name are two assemblies.
    kept = {}
    for a in copies:
        key = (a.runtime_dll.owner, a.runtime_dll.basename)
        other = kept.get(key)
        if not other or (other.target_framework != target_framework and a.target_framework == target_framework):
            kept[key] = a
    dropped = {}
    for a in copies:
        if kept[(a.runtime_dll.owner, a.runtime_dll.basename)] != a:
            for f in [a.runtime_dll, a.pdb] + list(a.compile_refs):
                dropped[f] = True
    return struct(kept = kept, dropped = dropped)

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
'--toolchain_resolution_debug=\\Q{}\\E'.""".format(
        ctx.label,
        tfm or "\"\"",
        # The flag is a regex over canonical labels, and the root module's have no repo name.
        str(Label(_TOOLCHAIN_TYPE)).removeprefix("@@"),
    ))
