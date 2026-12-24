load("@bazel_skylib//lib:unittest.bzl", "analysistest", "asserts")
load("@rules_csharp//csharp:ide.bzl", "CSharpIdeInfo", "csharp_ide")
load("//csharp/private:aspects.bzl", "CSharpProtoGenInfo", "PROTO_TOOLCHAIN", "csharp_proto_aspect", "lang_toolchain")

def _proto_action_test_impl(ctx):
    env = analysistest.begin(ctx)

    actions = analysistest.target_actions(env)

    # protoc runs in the aspect on the proto_library, so this target only has the compile.
    asserts.equals(env, [], [a for a in actions if a.mnemonic.startswith("ProtocGen")])

    compile_actions = [a for a in actions if a.mnemonic == "CSharpCompile"]
    asserts.equals(env, 1, len(compile_actions))
    compile_inputs = [f.basename for f in compile_actions[0].inputs.to_list()]
    asserts.true(
        env,
        "greeter_proto_cs" in compile_inputs,
        "Expected generated greeter_proto_cs directory in CSharpCompile inputs, got: %s" % compile_inputs,
    )

    return analysistest.end(env)

proto_action_test = analysistest.make(_proto_action_test_impl)

def _proto_reference_aliases_test_impl(ctx):
    env = analysistest.begin(ctx)

    compile_actions = [a for a in analysistest.target_actions(env) if a.mnemonic == "CSharpCompile"]
    asserts.equals(env, 1, len(compile_actions))
    refs = [arg for arg in compile_actions[0].argv if arg.startswith("-reference:GP=")]
    asserts.equals(env, 1, len(refs), "Expected one -reference:GP=, got: %s" % compile_actions[0].argv)

    return analysistest.end(env)

proto_reference_aliases_test = analysistest.make(_proto_reference_aliases_test_impl)

def _missing_import_test_impl(ctx):
    env = analysistest.begin(ctx)
    asserts.expect_failure(env, "no csharp_proto_library in deps or exports compiles:\n  //tests/analysis:greeter.proto\n")
    return analysistest.end(env)

missing_import_test = analysistest.make(_missing_import_test_impl, expect_failure = True)

_ProtocInfo = provider(doc = "The protoc the C# proto toolchain runs.", fields = ["path"])

def _protoc_probe_impl(_target, ctx):
    return [_ProtocInfo(path = lang_toolchain(ctx, PROTO_TOOLCHAIN).proto_compiler.executable.path)]

# Resolves the C# proto toolchain on the proto_library the same way csharp_proto_aspect does.
_protoc_probe = aspect(
    implementation = _protoc_probe_impl,
    toolchains = [PROTO_TOOLCHAIN],
)

def _prebuilt_protoc_test_impl(ctx):
    env = analysistest.begin(ctx)
    target = analysistest.target_under_test(env)

    # .bazelrc prefers the prebuilt protoc, so the aspect must not run one built from source.
    protoc = target[_ProtocInfo].path
    asserts.true(
        env,
        "prebuilt_protoc" in protoc,
        "Expected protoc from the prebuilt proto toolchain, got: %s" % protoc,
    )
    outputs = [f.short_path for f in target[CSharpProtoGenInfo].srcs]
    asserts.equals(env, ["tests/analysis/greeter_proto_cs"], outputs)

    return analysistest.end(env)

prebuilt_protoc_test = analysistest.make(
    _prebuilt_protoc_test_impl,
    extra_target_under_test_aspects = [csharp_proto_aspect, _protoc_probe],
)

def _proto_ide_test_impl(ctx):
    env = analysistest.begin(ctx)
    project = analysistest.target_under_test(env)[CSharpIdeInfo].project

    # protoc writes into a directory, which an IDE project compiles as a glob of the .cs files in it.
    generated = [p.partition("/bin/")[2] for p in project.generated_sources]
    asserts.true(
        env,
        "tests/analysis/greeter_proto_cs/**/*.cs" in generated,
        "Expected greeter_proto_cs glob in generated_sources, got: %s" % generated,
    )

    return analysistest.end(env)

proto_ide_test = analysistest.make(
    _proto_ide_test_impl,
    extra_target_under_test_aspects = [csharp_ide],
)
