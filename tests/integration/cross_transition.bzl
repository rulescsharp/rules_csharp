"""Builds a binary for another platform so a test can check the cross-built output."""

def _platform_transition_impl(_settings, attr):
    return {"//command_line_option:platforms": str(attr.platform)}

_platform_transition = transition(
    implementation = _platform_transition_impl,
    inputs = [],
    outputs = ["//command_line_option:platforms"],
)

def _cross_binary_impl(ctx):
    exe_file = ctx.attr.binary[0][DefaultInfo].files.to_list()[0]
    out_file = ctx.actions.declare_file(ctx.label.name + "_bin")
    ctx.actions.symlink(output = out_file, target_file = exe_file)
    return [DefaultInfo(files = depset([out_file]), runfiles = ctx.runfiles(files = [out_file]))]

cross_binary = rule(
    implementation = _cross_binary_impl,
    attrs = {
        "binary": attr.label(cfg = _platform_transition),
        "platform": attr.label(mandatory = True),
        "_allowlist_function_transition": attr.label(
            default = "@bazel_tools//tools/allowlists/function_transition_allowlist",
        ),
    },
)
