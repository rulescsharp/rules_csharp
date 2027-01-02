"""Package and SDK special cases, in one table.

Rule logic reads these rows instead of naming a package or SDK, so each case lives in one place. Every row names the
test in //tests/analysis that covers it. tools/check_quirks.py fails CI when rule logic names a package or SDK
outside this file, or a row's test is missing. docs/design/quirks.md has the reasoning.
"""

_HOSTING_USINGS = [
    "Microsoft.Extensions.Configuration",
    "Microsoft.Extensions.DependencyInjection",
    "Microsoft.Extensions.Hosting",
    "Microsoft.Extensions.Logging",
]

def _sdk(
        test,
        framework_references = [],
        implicit_usings = [],
        razor = False,
        web_analyzers = False,
        application_parts = False,
        runtime_config = {},
        content_root = False,
        hosting_reference = ""):
    return struct(
        test = test,
        # Shared frameworks the SDK references.
        framework_references = framework_references,
        # Namespaces it adds to the implicit usings, after the ones every SDK adds.
        implicit_usings = implicit_usings,
        # Whether it passes the Razor source generator to every compile, which compiles .razor and .cshtml srcs.
        razor = razor,
        # Whether it passes the ASP.NET Core analyzers that ship in the SDK.
        web_analyzers = web_analyzers,
        # Whether an executable names the assemblies it depends on that use MVC as MVC application parts.
        application_parts = application_parts,
        # configProperties it adds to the runtimeconfig.json.
        runtime_config = runtime_config,
        # Whether bazel run sets DOTNET_CONTENTROOT, since its host defaults the content root to the working directory.
        content_root = content_root,
        # Start of the assembly name that its implicit usings need a reference to, when no shared framework brings it.
        hosting_reference = hosting_reference,
    )

QUIRKS = struct(
    # The shared framework every app runs on, always referenced.
    netcore_app = struct(name = "Microsoft.NETCore.App", test = "framework_reference_action_test"),

    # The ASP.NET Core shared framework, the only one framework_references takes.
    aspnetcore_app = struct(name = "Microsoft.AspNetCore.App", test = "framework_reference_action_test"),

    # The project SDKs the sdk attribute takes, from Sdk.props and Sdk.targets of each.
    default_sdk = "Microsoft.NET.Sdk",
    sdks = {
        "Microsoft.NET.Sdk": _sdk(test = "sdk_quirks_action_test"),
        "Microsoft.NET.Sdk.Razor": _sdk(
            test = "razor_sdk_quirks_action_test",
            razor = True,
            application_parts = True,
        ),
        "Microsoft.NET.Sdk.Web": _sdk(
            test = "web_sdk_quirks_action_test",
            framework_references = ["Microsoft.AspNetCore.App"],
            implicit_usings = [
                "System.Net.Http.Json",
                "Microsoft.AspNetCore.Builder",
                "Microsoft.AspNetCore.Hosting",
                "Microsoft.AspNetCore.Http",
                "Microsoft.AspNetCore.Routing",
            ] + _HOSTING_USINGS,
            razor = True,
            web_analyzers = True,
            application_parts = True,
            runtime_config = {"System.GC.Server": True},
            content_root = True,
        ),
        "Microsoft.NET.Sdk.Worker": _sdk(
            test = "worker_sdk_quirks_action_test",
            implicit_usings = _HOSTING_USINGS,
            content_root = True,
            hosting_reference = "Microsoft.Extensions.Hosting.Abstractions.",
        ),
    },

    # The implicit usings every SDK adds, and the ones it adds from a .NET major version on.
    # RuleImplicitUsings in tools/CsprojSync.cs keeps a copy of these for sync --from-csproj.
    implicit_usings = struct(
        namespaces = [
            "System",
            "System.Collections.Generic",
            "System.IO",
            "System.Linq",
            "System.Net.Http",
            "System.Threading",
            "System.Threading.Tasks",
        ],
        since = {11: ["System.Net.Http.Json"]},
        test = "net11_http_json_using_action_test",
    ),

    # MvcApplicationPartsDiscovery.targets of the Razor SDK, which the Web SDK imports. An assembly that references
    # one of these, directly or through another referenced assembly, is an application part.
    mvc_application_parts = struct(
        assemblies = [
            "Microsoft.AspNetCore.Mvc",
            "Microsoft.AspNetCore.Mvc.Abstractions",
            "Microsoft.AspNetCore.Mvc.ApiExplorer",
            "Microsoft.AspNetCore.Mvc.Core",
            "Microsoft.AspNetCore.Mvc.Cors",
            "Microsoft.AspNetCore.Mvc.DataAnnotations",
            "Microsoft.AspNetCore.Mvc.Formatters.Json",
            "Microsoft.AspNetCore.Mvc.Formatters.Xml",
            "Microsoft.AspNetCore.Mvc.Localization",
            "Microsoft.AspNetCore.Mvc.NewtonsoftJson",
            "Microsoft.AspNetCore.Mvc.Razor",
            "Microsoft.AspNetCore.Mvc.RazorPages",
            "Microsoft.AspNetCore.Mvc.TagHelpers",
            "Microsoft.AspNetCore.Mvc.ViewFeatures",
        ],
        test = "mvc_application_parts_action_test",
    ),

    # configProperties every app gets, like dotnet build.
    runtime_config = struct(
        properties = {"System.Reflection.NullabilityInfoContext.IsSupported": True},
        test = "runtimeconfig_action_test",
    ),

    # The configProperties key that turns off the invariant mode tests default to.
    invariant_globalization = struct(property = "System.Globalization.Invariant", test = "test_invariant_default_action_test"),

    # _AddEmbeddedValidationAttribute in the Razor SDK writes these two sources and adds their global using, also
    # when implicit usings are off, for net10.0 and later projects that have .razor components.
    razor_embedded_validation = struct(
        since = 10,
        sources = {
            "EmbeddedAttribute.cs": """// <auto-generated/>
namespace Microsoft.CodeAnalysis
{
internal sealed partial class EmbeddedAttribute : global::System.Attribute
{
}
}
""",
            "ValidatableTypeAttribute.cs": """// <auto-generated/>
namespace Microsoft.Extensions.Validation.Embedded
{
[global::Microsoft.CodeAnalysis.EmbeddedAttribute]
[global::System.AttributeUsage(global::System.AttributeTargets.Class)]
internal sealed class ValidatableTypeAttribute : global::System.Attribute
{
}
}
""",
        },
        global_using = "Microsoft.Extensions.Validation.Embedded",
        test = "razor_embedded_validation_test",
    ),

    # ResolveOffByDefaultAnalyzers in the SDK drops these generators by file name, from targeting packs and packages alike,
    # unless the project turns them on with the property that the rule attribute is named after. PublishTrimmed and
    # PublishAot turn both on. Each adds its interceptors namespace when on, also in a project that doesn't reference the
    # pack. A package whose targets remove its own copy unless that property is on, like
    # Microsoft.Extensions.Configuration.Binder, keeps it, and it runs when on without the pack.
    off_by_default_generators = struct(
        generators = {
            "enable_request_delegate_generator": struct(
                dll = "Microsoft.AspNetCore.Http.RequestDelegateGenerator.dll",
                namespace = "Microsoft.AspNetCore.Http.Generated",
                property = "EnableRequestDelegateGenerator",
            ),
            "enable_configuration_binding_generator": struct(
                dll = "Microsoft.Extensions.Configuration.Binder.SourceGeneration.dll",
                namespace = "Microsoft.Extensions.Configuration.Binder.SourceGeneration",
                property = "EnableConfigurationBindingGenerator",
            ),
        },
        test = "off_by_default_generators_action_test",
    ),

    # PublishTrimmed, PublishAot, PublishSingleFile, IsTrimmable and IsAotCompatible turn on the MSBuild property that each
    # attribute is named after. PublishTrimmed, which PublishAot turns on too, turns on trim analysis unless the project
    # turns it off. Any of them brings the Microsoft.NET.ILLink.Tasks pack, whose analyzers compiles then pass. Its props
    # make these properties visible to the analyzers, empty unless set, the last two from the .NET 10 pack on.
    illink_analyzers = struct(
        publish_trimmed = struct(attribute = "publish_trimmed", turns_on = "EnableTrimAnalyzer"),
        attributes = {
            "enable_aot_analyzer": "EnableAotAnalyzer",
            "enable_single_file_analyzer": "EnableSingleFileAnalyzer",
            "enable_trim_analyzer": "EnableTrimAnalyzer",
        },
        compiler_visible_properties = [
            "EnableAotAnalyzer",
            "EnableSingleFileAnalyzer",
            "EnableTrimAnalyzer",
            "IncludeAllContentForSelfExtract",
        ],
        since = {10: ["VerifyReferenceTrimCompatibility", "VerifyReferenceAotCompatibility"]},
        test = "illink_analyzers_action_test",
    ),

    # The SDK lets the validations generator intercept AddValidation from net10.0 on, in every project.
    validation_interceptors = struct(namespace = "Microsoft.Extensions.Validation.Generated", since = 10, test = "interceptors_namespaces_action_test"),

    # Microsoft.CodeAnalysis.NetAnalyzers takes over from the SDK's copy of each analyzer dll it ships, and its
    # buildTransitive/config holds an AnalysisLevel config per version that its targets pass.
    net_analyzers = struct(
        package_id = "Microsoft.CodeAnalysis.NetAnalyzers",
        dlls = ["Microsoft.CodeAnalysis.NetAnalyzers.dll", "Microsoft.CodeAnalysis.CSharp.NetAnalyzers.dll"],
        analysis_level_configs = "buildTransitive/config/analysislevel_*_default.globalconfig",
        test = "net_analyzers_real_package_action_test",
    ),

    # EnforceCodeStyleInBuild passes the C# code style analyzers of the SDK and the build properties they read.
    code_style_analyzers = struct(
        attribute = "enforce_code_style_in_build",
        compiler_visible_properties = ["EffectiveAnalysisLevelStyle", "EnableCodeStyleSeverity"],
        test = "code_style_analyzers_action_test",
    ),

    # MSTest.Analyzers's targets add the global config of MSTestAnalysisMode, Default unless the project sets it, as
    # an EditorConfigFiles item that dotnet build passes to csc.
    mstest_analyzers = struct(
        package_id = "MSTest.Analyzers",
        editorconfig_files = "globalconfigs/mstest-default.globalconfig",
        test = "mstest_analyzer_config_action_test",
    ),

    # xunit.v3.core's targets give a library test a Main, since its VSTest adapter starts the test's apphost.
    xunit_v3 = struct(entry_point_dll = "xunit.v3.core.dll", test = "xunit3_entry_point_action_test"),

    # Microsoft.NET.Test.Sdk brings the testhost vstest runs a library test in.
    test_sdk = struct(package_id = "Microsoft.NET.Test.Sdk", testhost = "testhost.dll", test = "missing_test_sdk_test"),

    # Microsoft.NET.Test.Sdk's targets make a test with its testhost an exe, with an empty Main in this file, unless
    # another package sets GenerateProgramFile to false, as xunit.v3.core does.
    test_sdk_program = struct(file = "Microsoft.NET.Test.Sdk.Program.cs", test = "test_sdk_program_action_test"),

    # The Coverlet console that bazel coverage runs a test under.
    coverlet = struct(console_dll = "coverlet.console.dll", test = "coverage_includes_action_test"),
)
