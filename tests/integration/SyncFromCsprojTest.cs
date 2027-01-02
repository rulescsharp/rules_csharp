using System;
using System.Diagnostics;
using System.IO;
using System.Linq;
using RulesCsharp.Tests;

// sync --from-csproj writes BUILD.bazel files from SDK-style projects as dotnet msbuild evaluates them.
var sync = Runfiles.Find("//csharp:sync", key => key.EndsWith("csharp/sync" + (OperatingSystem.IsWindows() ? ".exe" : ""), StringComparison.Ordinal));

void Expect(bool condition, string failure)
{
    if (!condition)
    {
        throw new Exception("FAILED: " + failure);
    }
}

var root = Path.Combine(Environment.GetEnvironmentVariable("TEST_TMPDIR") ?? Path.GetTempPath(), "from_csproj_ws");
var home = Path.Combine(root, ".home");
void Write(string path, string text)
{
    Directory.CreateDirectory(Path.GetDirectoryName(Path.Combine(root, path))!);
    File.WriteAllText(Path.Combine(root, path), text);
}

Write("MODULE.bazel", "");
Write("Directory.Build.props", """
    <Project>
      <PropertyGroup>
        <TargetFramework>net10.0</TargetFramework>
      </PropertyGroup>
    </Project>
    """);
Write("lib/Lib.csproj", """
    <Project Sdk="Microsoft.NET.Sdk">
      <PropertyGroup>
        <AssemblyName>Acme.Lib</AssemblyName>
        <AllowUnsafeBlocks>True</AllowUnsafeBlocks>
        <DefineConstants>$(DefineConstants);ACME</DefineConstants>
      </PropertyGroup>
    </Project>
    """);
Write("lib/Lib.cs", "namespace Acme; public static class Lib { public static int Answer => 42; }");
Write("lib/obj/Leftover.cs", "this is not C#");
Write("app/App.csproj", """
    <Project Sdk="Microsoft.NET.Sdk">
      <PropertyGroup>
        <OutputType>exe</OutputType>
      </PropertyGroup>
      <ItemGroup>
        <ProjectReference Include="../lib/Lib.csproj" />
        <PackageReference Include="Newtonsoft.Json" Version="13.0.3" />
      </ItemGroup>
    </Project>
    """);
Write("app/Program.cs", "System.Console.WriteLine(Acme.Lib.Answer);");
Write("app.tests/App.Tests.csproj", """
    <Project Sdk="Microsoft.NET.Sdk">
      <ItemGroup>
        <ProjectReference Include="../lib/Lib.csproj" />
        <ProjectReference Include="../app/App.csproj" />
        <PackageReference Include="Microsoft.NET.Test.Sdk" Version="17.12.0" />
        <PackageReference Include="xunit" Version="2.9.2" />
      </ItemGroup>
    </Project>
    """);
Write("app.tests/LibTest.cs", "public class LibTest { }");
// MSTest 4.0.1 needs Microsoft.NET.Test.Sdk 18.0.0, which app.tests pins lower, as the dotnet new mstest and xunit
// templates of SDK 10 do. Each project restores on its own, so the shared lock must not fail on the downgrade.
Write("mstest/MSTest.Tests.csproj", """
    <Project Sdk="Microsoft.NET.Sdk">
      <PropertyGroup>
        <GenerateProgramFile>false</GenerateProgramFile>
      </PropertyGroup>
      <ItemGroup>
        <PackageReference Include="MSTest" Version="4.0.1" />
      </ItemGroup>
    </Project>
    """);
Write("mstest/MSTestTest.cs", "public class MSTestTest { }");
Write("flags/Flags.csproj", """
    <Project Sdk="Microsoft.NET.Sdk">
      <PropertyGroup>
        <TreatWarningsAsErrors>True</TreatWarningsAsErrors>
        <WarningsNotAsErrors>$(WarningsNotAsErrors);CS0219</WarningsNotAsErrors>
        <CheckForOverflowUnderflow>true</CheckForOverflowUnderflow>
        <NoWarn>$(NoWarn);CS0168;NU1603</NoWarn>
        <ImplicitUsings>disable</ImplicitUsings>
        <Nullable>disable</Nullable>
        <Version>2.1.0</Version>
        <Company>Acme</Company>
      </PropertyGroup>
      <ItemGroup>
        <InternalsVisibleTo Include="Flags.Tests" />
        <EmbeddedResource Include="Strings.resx" />
        <Content Include="data.json" />
        <Content Include="settings.json" CopyToOutputDirectory="PreserveNewest" />
        <None Update="notes.txt" CopyToOutputDirectory="Always" />
        <None Include="linked.txt" Link="linked/linked.txt" CopyToOutputDirectory="Always" />
        <None Include="linkbase.txt" LinkBase="sub" CopyToOutputDirectory="Always" />
        <None Include="renamed.txt" TargetPath="renamed/renamed.txt" CopyToOutputDirectory="Always" />
        <None Include="samepath.txt" TargetPath="samepath.txt" CopyToOutputDirectory="Always" />
        <Content Include="ifdiff.json" CopyToOutputDirectory="IfDifferent" />
        <None Update="ifdiff.txt" CopyToOutputDirectory="IfDifferent" />
        <Content Include="ifdiff_linked.json" Link="linked/ifdiff_linked.json" CopyToOutputDirectory="IfDifferent" />
        <None Include="ifdiff_renamed.txt" TargetPath="renamed/ifdiff_renamed.txt" CopyToOutputDirectory="IfDifferent" />
        <AdditionalFiles Include="data.txt" />
        <EditorConfigFiles Include=".editorconfig" />
        <Reference Include="Legacy">
          <HintPath>vendor\Legacy.dll</HintPath>
        </Reference>
        <Using Include="System.Math" Static="True" />
        <Using Include="System.Text.StringBuilder" Alias="SB" />
      </ItemGroup>
    </Project>
    """);
Write("flags/Flags.cs", "public static class Flags { }");
Write("flags/settings.json", "{}");
Write("flags/notes.txt", "notes");
Write("flags/linked.txt", "linked");
Write("flags/linkbase.txt", "linkbase");
Write("flags/renamed.txt", "renamed");
Write("flags/samepath.txt", "samepath");
Write("flags/ifdiff.json", "{}");
Write("flags/ifdiff.txt", "ifdiff");
Write("flags/ifdiff_linked.json", "{}");
Write("flags/ifdiff_renamed.txt", "ifdiff_renamed");
// A Razor class library uses the Razor SDK, whose Razor Content items go into srcs like a Web SDK project's.
Write("rcl/Rcl.csproj", """
    <Project Sdk="Microsoft.NET.Sdk.Razor">
      <ItemGroup>
        <SupportedPlatform Include="browser" />
      </ItemGroup>
    </Project>
    """);
Write("rcl/Component1.razor", "<div>Rcl</div>");
Write("rcl/_Imports.razor", "@using Microsoft.AspNetCore.Components");
Write("web/Web.csproj", """
    <Project Sdk="Microsoft.NET.Sdk.Web">
      <PropertyGroup>
        <ImplicitUsings>enable</ImplicitUsings>
        <Nullable>enable</Nullable>
        <PublishAot>true</PublishAot>
        <EnforceCodeStyleInBuild>true</EnforceCodeStyleInBuild>
      </PropertyGroup>
      <ItemGroup>
        <Using Include="System.Text" />
        <Using Include="System.IO" />
        <Using Include="System.Text" />
      </ItemGroup>
    </Project>
    """);
Write("web/Program.cs", "WebApplication.CreateBuilder(args).Build().Run();");
Write("web/Hello.razor", "<p>Hello</p>");
Write("web/Pages/Index.cshtml", "@page\n<p>Index</p>");
// A Blazor app has .razor files and no .cshtml ones, and the glob must match each pattern it names.
Write("blazor/Blazor.csproj", """<Project Sdk="Microsoft.NET.Sdk.Web" />""");
Write("blazor/Program.cs", "WebApplication.CreateBuilder(args).Build().Run();");
Write("blazor/App.razor", "<p>App</p>");
Write("worker/Worker.csproj", """<Project Sdk="Microsoft.NET.Sdk.Worker" />""");
Write("worker/Program.cs", "System.Console.WriteLine();");
// SDK 11 adds System.Net.Http.Json for net11.0, and so does implicit_usings.
Write("json/Json.csproj", """
    <Project Sdk="Microsoft.NET.Sdk">
      <PropertyGroup>
        <TargetFramework>net11.0</TargetFramework>
        <ImplicitUsings>enable</ImplicitUsings>
      </PropertyGroup>
    </Project>
    """);
Write("json/Json.cs", "public static class Json { public static object Content => JsonContent.Create(1); }");
// A migrated project declares its assembly attributes in a source, so none are generated.
Write("info/Info.csproj", """
    <Project Sdk="Microsoft.NET.Sdk">
      <PropertyGroup>
        <GenerateAssemblyInfo>false</GenerateAssemblyInfo>
        <Version>2.1.0</Version>
      </PropertyGroup>
    </Project>
    """);
Write("info/Properties/AssemblyInfo.cs", "[assembly: System.Reflection.AssemblyVersion(\"2.1.0.0\")]");
// Turning off one generated attribute turns them all off, which is reported.
Write("partial/Partial.csproj", """
    <Project Sdk="Microsoft.NET.Sdk">
      <PropertyGroup>
        <GenerateAssemblyInformationalVersionAttribute>False</GenerateAssemblyInformationalVersionAttribute>
        <Nullable>maybe</Nullable>
      </PropertyGroup>
    </Project>
    """);
Write("partial/Partial.cs", "[assembly: System.Reflection.AssemblyInformationalVersion(\"2.1.0\")]");
// A package that Directory.Build.props adds gets a lock entry too.
Write("props/Directory.Build.props", """
    <Project>
      <Import Project="../Directory.Build.props" />
      <ItemGroup>
        <PackageReference Include="Humanizer.Core" Version="2.14.1" />
      </ItemGroup>
    </Project>
    """);
Write("props/Props.csproj", """<Project Sdk="Microsoft.NET.Sdk" />""");
Write("props/Props.cs", "public static class Props { }");
// netstandard gets NETStandard.Library from the SDK, which is no dep, and the framework is reported.
Write("std/Std.csproj", """
    <Project Sdk="Microsoft.NET.Sdk">
      <PropertyGroup>
        <TargetFramework>netstandard2.0</TargetFramework>
      </PropertyGroup>
    </Project>
    """);
Write("std/Std.cs", "public static class Std { }");
// An OS-specific framework is reported too, since target_framework takes none.
Write("win/Win.csproj", """
    <Project Sdk="Microsoft.NET.Sdk">
      <PropertyGroup>
        <TargetFramework>net10.0-windows</TargetFramework>
      </PropertyGroup>
    </Project>
    """);
Write("win/Win.cs", "public static class Win { }");
// A project with only TargetFrameworks is evaluated for its first framework the rules build, which has the Compile items.
Write("multi/Directory.Build.props", "<Project />");
Write("multi/Multi.csproj", """
    <Project Sdk="Microsoft.NET.Sdk">
      <PropertyGroup>
        <TargetFrameworks>netstandard2.0;net8.0;net10.0</TargetFrameworks>
      </PropertyGroup>
    </Project>
    """);
Write("multi/Multi.cs", "public static class Multi { }");
// A package that already has a BUILD file is left alone.
Write("kept/Kept.csproj", """<Project Sdk="Microsoft.NET.Sdk" />""");
Write("kept/BUILD", "# hand written\n");

// eShop compiles shared files from outside the project's directory, as does a project linking another project's source.
Write("src/Shared/ActivityExtensions.cs", "public static class ActivityExtensions { }");
Write("src/EventBusRabbitMQ/EventBusRabbitMQ.csproj", """
    <Project Sdk="Microsoft.NET.Sdk">
      <ItemGroup>
        <Compile Include="../Shared/ActivityExtensions.cs" Link="ActivityExtensions.cs" />
        <Compile Include="../../worker/Worker.cs" Link="Worker.cs" />
        <Compile Include="../../../Outside.cs" />
        <Compile Include="../../kept/Kept.cs" />
      </ItemGroup>
    </Project>
    """);
Write("src/EventBusRabbitMQ/RabbitMQEventBus.cs", "public class RabbitMQEventBus { }");
Write("src/Catalog.API/Catalog.API.csproj", """
    <Project Sdk="Microsoft.NET.Sdk">
      <ItemGroup>
        <Compile Include="../Shared/ActivityExtensions.cs" Link="ActivityExtensions.cs" />
      </ItemGroup>
    </Project>
    """);
Write("kept/Kept.cs", "public class Kept { }");

Directory.CreateDirectory(Path.Combine(root, "out"));
// A link back to the workspace, like the one --symlink_prefix=out/ makes, is not walked.
Directory.CreateSymbolicLink(Path.Combine(root, "out", "ws"), root);

(int Code, string Output) RunSync(string? syncRoot = null)
{
    var psi = new ProcessStartInfo(sync) { UseShellExecute = false, RedirectStandardOutput = true, RedirectStandardError = true };
    psi.ArgumentList.Add("--from-csproj");
    psi.ArgumentList.Add($"--workspace={syncRoot ?? root}");
    psi.Environment.Remove("DOTNET_ROOT");
    psi.Environment["DOTNET_CLI_HOME"] = home;
    psi.Environment["NUGET_PACKAGES"] = Path.Combine(home, "packages");
    psi.Environment["HOME"] = home;
    // NuGet on Windows finds its user and machine-wide config folders through these, which a Bazel test doesn't inherit.
    psi.Environment["USERPROFILE"] = home;
    psi.Environment["APPDATA"] = home;
    psi.Environment["LOCALAPPDATA"] = home;
    psi.Environment["ProgramFiles"] = home;
    psi.Environment["ProgramFiles(x86)"] = home;
    psi.Environment["DOTNET_NOLOGO"] = "1";
    psi.Environment["DOTNET_CLI_TELEMETRY_OPTOUT"] = "1";
    using var p = Process.Start(psi)!;
    var error = p.StandardError.ReadToEndAsync();
    string output = p.StandardOutput.ReadToEnd();
    p.WaitForExit();
    Console.Write(output);
    Console.Error.Write(error.Result);
    // Hosted runners also have dotnet on PATH, which sync must not fall back to.
    Expect(!error.Result.Contains("No toolchain SDK in sync's runfiles", StringComparison.Ordinal), "sync evaluated projects with dotnet from PATH, not the toolchain's SDK.");
    return (p.ExitCode, output);
}

var (code, output) = RunSync();
Expect(code == 0, "sync --from-csproj exited nonzero.");

string Build(string dir)
{
    string text = File.ReadAllText(Path.Combine(root, dir, "BUILD.bazel"));
    Expect(!text.Contains('\r'), dir + "/BUILD.bazel has CRLF line endings.");
    return text;
}

var written = Directory.EnumerateFiles(root, "BUILD.bazel", new EnumerationOptions { RecurseSubdirectories = true, AttributesToSkip = FileAttributes.ReparsePoint })
    .Select(f => Path.GetRelativePath(root, f).Replace('\\', '/')).OrderBy(f => f, StringComparer.Ordinal);
Expect(written.SequenceEqual(new[] { "BUILD.bazel", "app.tests/BUILD.bazel", "app/BUILD.bazel", "blazor/BUILD.bazel", "flags/BUILD.bazel", "info/BUILD.bazel", "json/BUILD.bazel", "lib/BUILD.bazel", "mstest/BUILD.bazel", "multi/BUILD.bazel", "partial/BUILD.bazel", "props/BUILD.bazel", "rcl/BUILD.bazel", "src/Catalog.API/BUILD.bazel", "src/EventBusRabbitMQ/BUILD.bazel", "std/BUILD.bazel", "web/BUILD.bazel", "win/BUILD.bazel", "worker/BUILD.bazel" }), "sync wrote other BUILD files: " + string.Join(", ", written));

var lib = Build("lib");
Expect(lib.Contains("csharp_library(\n    name = \"Lib\",", StringComparison.Ordinal), "lib/BUILD.bazel has no csharp_library Lib:\n" + lib);
Expect(lib.Contains("glob([\"**/*.cs\"], exclude = [\"bin/**\", \"obj/**\"])", StringComparison.Ordinal), "lib srcs is not the default glob without bin and obj:\n" + lib);
Expect(lib.Contains("output_assembly = \"Acme.Lib\"", StringComparison.Ordinal), "AssemblyName did not become output_assembly:\n" + lib);
Expect(lib.Contains("allow_unsafe_blocks = True", StringComparison.Ordinal), "AllowUnsafeBlocks was dropped:\n" + lib);
Expect(lib.Contains("\"ACME\"", StringComparison.Ordinal) && !lib.Contains("\"NET10_0\"", StringComparison.Ordinal), "defines should hold ACME and none of the SDK's implicit symbols:\n" + lib);
Expect(lib.Contains("target_framework = \"net10.0\"", StringComparison.Ordinal), "TargetFramework from Directory.Build.props was missed:\n" + lib);
Expect(lib.Contains("visibility = [\"//visibility:public\"]", StringComparison.Ordinal), "the library is not visible to the projects that reference it:\n" + lib);

var app = Build("app");
Expect(app.Contains("csharp_binary(\n    name = \"App\",", StringComparison.Ordinal), "app/BUILD.bazel has no csharp_binary App:\n" + app);
Expect(app.Contains("\"//lib:Lib\"", StringComparison.Ordinal) && !app.Contains("//out/", StringComparison.Ordinal), "ProjectReference did not become //lib:Lib:\n" + app);
Expect(app.Contains("\"@nuget//:Newtonsoft.Json\"", StringComparison.Ordinal), "PackageReference did not become @nuget//:Newtonsoft.Json:\n" + app);

var tests = Build("app.tests");
Expect(tests.Contains("csharp_test(\n    name = \"App.Tests\",", StringComparison.Ordinal), "app.tests/BUILD.bazel has no csharp_test:\n" + tests);
Expect(tests.Contains("target_type = \"library\"", StringComparison.Ordinal), "the test project is not a library csharp_test:\n" + tests);
// A test can reference an app as well as a library, so a referenced binary is visible and one nothing references is not.
Expect(tests.Contains("\"//app:App\"", StringComparison.Ordinal) && app.Contains("visibility = [\"//visibility:public\"]", StringComparison.Ordinal), "the app the tests reference is not visible to them:\n" + tests + app);
Expect(!Build("worker").Contains("visibility", StringComparison.Ordinal), "a binary nothing references became public:\n" + Build("worker"));

// MSTest sets IsTestProject in package props that only a restore imports, so the package itself marks the test.
var mstest = Build("mstest");
Expect(mstest.Contains("csharp_test(\n    name = \"MSTest.Tests\",", StringComparison.Ordinal) && mstest.Contains("target_type = \"library\"", StringComparison.Ordinal), "the MSTest project is not a library csharp_test:\n" + mstest);
Expect(mstest.Contains("generate_program_file = False", StringComparison.Ordinal) && !tests.Contains("generate_program_file", StringComparison.Ordinal), "GenerateProgramFile false did not become generate_program_file = False on the MSTest project only:\n" + mstest + tests);

// Settings with a matching attribute carry over, and the SDK's own defaults stay out.
var flags = Build("flags");
Expect(flags.Contains("warn_as_error = True", StringComparison.Ordinal), "TreatWarningsAsErrors did not become warn_as_error:\n" + flags);
Expect(flags.Contains("nowarn = [\"CS0168\"]", StringComparison.Ordinal), "nowarn should hold only CS0168, without 1701, 1702 and NU codes:\n" + flags);
Expect(flags.Contains("implicit_usings = False", StringComparison.Ordinal), "ImplicitUsings disable did not become implicit_usings = False:\n" + flags);
Expect(flags.Contains("internals_visible_to = [\"Flags.Tests\"]", StringComparison.Ordinal), "InternalsVisibleTo did not become internals_visible_to:\n" + flags);
Expect(!lib.Contains("nowarn", StringComparison.Ordinal) && !lib.Contains("warn_as_error", StringComparison.Ordinal), "a project without NoWarn or TreatWarningsAsErrors got them:\n" + lib);
Expect(lib.Contains("implicit_usings = False", StringComparison.Ordinal), "a project without ImplicitUsings has none in MSBuild, so it needs implicit_usings = False:\n" + lib);
Expect(flags.Contains("nullable = \"disable\"", StringComparison.Ordinal), "Nullable disable did not become nullable = \"disable\":\n" + flags);
Expect(lib.Contains("nullable = \"disable\"", StringComparison.Ordinal), "a project without Nullable has it off in MSBuild, so it needs nullable = \"disable\":\n" + lib);
// What compile can't follow is reported, not dropped.
Expect(output.Contains("flags/Flags.csproj: EmbeddedResource Strings.resx", StringComparison.Ordinal), "EmbeddedResource was not reported:\n" + output);
Expect(output.Contains("flags/Flags.csproj: Content data.json", StringComparison.Ordinal), "Content was not reported:\n" + output);
Expect(flags.Contains("content = [\n        \"ifdiff.json\",\n        \"ifdiff.txt\",\n        \"linkbase.txt\",\n        \"notes.txt\",\n        \"samepath.txt\",\n        \"settings.json\",\n    ]", StringComparison.Ordinal) && !output.Contains("flags/Flags.csproj: Content settings.json", StringComparison.Ordinal) && !output.Contains("flags/Flags.csproj: Content ifdiff.json", StringComparison.Ordinal) && !output.Contains("flags/Flags.csproj: None notes.txt", StringComparison.Ordinal) && !output.Contains("flags/Flags.csproj: None ifdiff.txt", StringComparison.Ordinal) && !output.Contains("flags/Flags.csproj: None linkbase.txt", StringComparison.Ordinal) && !output.Contains("flags/Flags.csproj: None samepath.txt", StringComparison.Ordinal), "copied Content and None items did not become content:\n" + flags + output);
Expect(output.Contains("flags/Flags.csproj: None linked.txt is copied to another path, add it to copy_to_output by hand.", StringComparison.Ordinal) && !flags.Contains("linked.txt", StringComparison.Ordinal), "a None item copied under a Link was not reported for copy_to_output:\n" + flags + output);
Expect(output.Contains("flags/Flags.csproj: None renamed.txt is copied to another path, add it to copy_to_output by hand.", StringComparison.Ordinal) && !flags.Contains("renamed.txt", StringComparison.Ordinal), "a None item copied under a TargetPath was not reported for copy_to_output:\n" + flags + output);
Expect(output.Contains("flags/Flags.csproj: Content ifdiff_linked.json is copied to another path, add it to copy_to_output by hand.", StringComparison.Ordinal) && !flags.Contains("ifdiff_linked.json", StringComparison.Ordinal), "a Content item copied with IfDifferent under a Link was not reported for copy_to_output:\n" + flags + output);
Expect(output.Contains("flags/Flags.csproj: None ifdiff_renamed.txt is copied to another path, add it to copy_to_output by hand.", StringComparison.Ordinal) && !flags.Contains("ifdiff_renamed.txt", StringComparison.Ordinal), "a None item copied with IfDifferent under a TargetPath was not reported for copy_to_output:\n" + flags + output);
var rcl = Build("rcl");
Expect(rcl.Contains("sdk = \"Microsoft.NET.Sdk.Razor\"", StringComparison.Ordinal) && rcl.Contains("srcs = glob([\"**/*.razor\"], exclude = [\"bin/**\", \"obj/**\"])", StringComparison.Ordinal) && !output.Contains("rcl/Rcl.csproj: Content", StringComparison.Ordinal), "the Razor class library did not get sdk = Microsoft.NET.Sdk.Razor and its Razor files in srcs:\n" + rcl + output);
Expect(output.Contains("flags/Flags.csproj: Using System.Math is Static", StringComparison.Ordinal) && output.Contains("flags/Flags.csproj: Using System.Text.StringBuilder is an Alias", StringComparison.Ordinal) && !flags.Contains("System.Math", StringComparison.Ordinal), "Static and Alias usings were not reported:\n" + output);
Expect(flags.Contains("version = \"2.1.0\"", StringComparison.Ordinal) && !output.Contains("Version 2.1.0 differs", StringComparison.Ordinal), "Version did not become version:\n" + flags + output);
Expect(output.Contains("flags/Flags.csproj: Company Acme differs", StringComparison.Ordinal), "Company was not reported:\n" + output);
Expect(!flags.Contains("generate_assembly_info", StringComparison.Ordinal) && !lib.Contains("generate_assembly_info", StringComparison.Ordinal) && !output.Contains("lib/Lib.csproj: Version", StringComparison.Ordinal) && !output.Contains("lib/Lib.csproj: Company", StringComparison.Ordinal) && !output.Contains("lib/Lib.csproj: Product", StringComparison.Ordinal), "the SDK's default assembly info was reported or turned off:\n" + lib + output);
var info = Build("info");
Expect(info.Contains("generate_assembly_info = False", StringComparison.Ordinal) && !output.Contains("info/Info.csproj: Version", StringComparison.Ordinal), "GenerateAssemblyInfo false did not become generate_assembly_info = False:\n" + info + output);
var partial = Build("partial");
Expect(!partial.Contains("nullable", StringComparison.Ordinal) && output.Contains("partial/Partial.csproj: Nullable maybe is not", StringComparison.Ordinal), "an unknown Nullable was written or not reported:\n" + partial + output);
Expect(partial.Contains("generate_assembly_info = False", StringComparison.Ordinal) && output.Contains("partial/Partial.csproj: GenerateAssemblyInformationalVersionAttribute false turns off", StringComparison.Ordinal), "GenerateAssemblyInformationalVersionAttribute false was not turned into generate_assembly_info = False and reported:\n" + partial + output);
var std = Build("std");
Expect(!std.Contains("NETStandard.Library", StringComparison.Ordinal) && output.Contains("std/Std.csproj: target framework netstandard2.0 is not supported", StringComparison.Ordinal), "netstandard2.0 got the SDK's implicit package or was not reported:\n" + std + output);
Expect(output.Contains("win/Win.csproj: target framework net10.0-windows is not supported", StringComparison.Ordinal), "net10.0-windows was not reported:\n" + output);
var multi = Build("multi");
Expect(multi.Contains("glob([\"**/*.cs\"], exclude = [\"bin/**\", \"obj/**\"])", StringComparison.Ordinal) && multi.Contains("target_framework = \"net8.0\"", StringComparison.Ordinal), "the multi-targeted project did not get the default glob and its first supported framework:\n" + multi);
Expect(output.Contains("multi/Multi.csproj targets netstandard2.0;net8.0;net10.0, wrote net8.0 only.", StringComparison.Ordinal), "the other target frameworks were not reported:\n" + output);
var web = Build("web");
Expect(web.Contains("sdk = \"Microsoft.NET.Sdk.Web\"", StringComparison.Ordinal) && !web.Contains("implicit_usings", StringComparison.Ordinal), "the Web SDK did not become sdk:\n" + web);
Expect(web.Contains("usings = [\"System.Text\"]", StringComparison.Ordinal), "usings should hold only System.Text, without the SDK's implicit usings and repeats:\n" + web);
Expect(!web.Contains("nullable", StringComparison.Ordinal), "Nullable enable is the default but was written:\n" + web);
Expect(web.Contains("srcs = glob([\"**/*.cs\", \"**/*.cshtml\", \"**/*.razor\"], exclude = [\"bin/**\", \"obj/**\"])", StringComparison.Ordinal) && !output.Contains("web/Web.csproj: Content", StringComparison.Ordinal), "the Web SDK's Razor files did not go into srcs:\n" + web + output);
Expect(web.Contains("enable_request_delegate_generator = True", StringComparison.Ordinal) && web.Contains("enable_configuration_binding_generator = True", StringComparison.Ordinal), "PublishAot did not turn on the generators the SDK turns on for it:\n" + web);
Expect(web.Contains("enable_aot_analyzer = True", StringComparison.Ordinal) && web.Contains("enable_single_file_analyzer = True", StringComparison.Ordinal) && web.Contains("enable_trim_analyzer = True", StringComparison.Ordinal) && web.Contains("publish_trimmed = True", StringComparison.Ordinal), "PublishAot did not turn on PublishTrimmed and the ILLink analyses the SDK turns on for it:\n" + web);
Expect(web.Contains("enforce_code_style_in_build = True", StringComparison.Ordinal), "EnforceCodeStyleInBuild was not written:\n" + web);
var blazor = Build("blazor");
Expect(!blazor.Contains("enforce_code_style_in_build", StringComparison.Ordinal), "a project without EnforceCodeStyleInBuild got it:\n" + blazor);
Expect(!blazor.Contains("generator", StringComparison.Ordinal) && !blazor.Contains("_analyzer", StringComparison.Ordinal) && !blazor.Contains("trimmed", StringComparison.Ordinal), "an app that isn't trimmed got the generators or ILLink analyses the SDK leaves off:\n" + blazor);
Expect(blazor.Contains("srcs = glob([\"**/*.cs\", \"**/*.razor\"], exclude = [\"bin/**\", \"obj/**\"])", StringComparison.Ordinal), "a Blazor app's glob should name only .cs and .razor:\n" + blazor);
var json = Build("json");
Expect(!json.Contains("usings", StringComparison.Ordinal), "System.Net.Http.Json on net11.0 comes from implicit_usings, so it doesn't belong in usings:\n" + json);
var worker = Build("worker");
var linked = Build("src/EventBusRabbitMQ");
Expect(linked.Contains(@"""//:src/Shared/ActivityExtensions.cs""", StringComparison.Ordinal) && linked.Contains(@"""//worker:Worker.cs""", StringComparison.Ordinal) && linked.Contains(@"""//kept:Kept.cs""", StringComparison.Ordinal) && linked.Contains(@"""RabbitMQEventBus.cs""", StringComparison.Ordinal) && !linked.Contains(@"Outside.cs", StringComparison.Ordinal), "linked Compile files did not become labels in the packages that contain them.");
Expect(Build("src/Catalog.API").Contains(@"srcs = [""//:src/Shared/ActivityExtensions.cs""],", StringComparison.Ordinal), "a project with only a linked Compile file lost it.");
Expect(Build(".") == @"exports_files([""src/Shared/ActivityExtensions.cs""])" + "\n", "the root package did not export the shared source.");
Expect(Build("worker").Contains(@"exports_files([""Worker.cs""])", StringComparison.Ordinal), "worker did not export the source another project links.");
Expect(output.Contains(@"src/EventBusRabbitMQ/EventBusRabbitMQ.csproj: ../../../Outside.cs is outside the package, add it by hand.", StringComparison.Ordinal), "a source outside the workspace was not reported.");
Expect(output.Contains(@"kept/BUILD: add exports_files([""Kept.cs""]) by hand", StringComparison.Ordinal), "a shared source in an existing package was not reported.");
Expect(worker.Contains("sdk = \"Microsoft.NET.Sdk.Worker\"", StringComparison.Ordinal), "the Worker SDK did not become sdk:\n" + worker);

Expect(!File.Exists(Path.Combine(root, "kept", "BUILD.bazel")) && File.ReadAllText(Path.Combine(root, "kept", "BUILD")) == "# hand written\n", "sync wrote into a package that already had a BUILD file.");

// Package references get the root lock file from the --bootstrap-lock restore, and the MODULE.bazel lines are printed.
string lockFile = Path.Combine(root, "packages.lock.json");
Expect(File.Exists(lockFile) && File.ReadAllText(lockFile).Contains("\"Newtonsoft.Json\"", StringComparison.Ordinal), "sync --from-csproj wrote no packages.lock.json with the package references.");
Expect(Build("props").Contains("\"@nuget//:Humanizer.Core\"", StringComparison.Ordinal) && File.ReadAllText(lockFile).Contains("\"Humanizer.Core\"", StringComparison.Ordinal), "the Directory.Build.props package is not both a dep and in the lock.");
var testSdk = System.Text.Json.JsonDocument.Parse(File.ReadAllText(lockFile)).RootElement.GetProperty("dependencies").EnumerateObject().First().Value.GetProperty("Microsoft.NET.Test.Sdk");
Expect(testSdk.GetProperty("resolved").GetString() == "18.0.0" && testSdk.GetProperty("type").GetString() == "Direct", "the lock should take Microsoft.NET.Test.Sdk 18.0.0, which MSTest needs, as a direct package:\n" + testSdk);
Expect(!File.Exists(Path.Combine(root, "Directory.Packages.props")) && !Directory.Exists(Path.Combine(root, ".bootstrap-lock")), "sync --from-csproj left Directory.Packages.props or the scratch project behind.");
string[] moduleLines =
{
    "nuget = use_extension(\"@rules_csharp//csharp:extensions.bzl\", \"nuget\")",
    "nuget.from_lock(packages_lock_json = \"//:packages.lock.json\")",
    "use_repo(nuget, \"nuget\")",
};
Expect(output.Replace("\r\n", "\n").Contains(string.Join("\n", moduleLines) + "\n", StringComparison.Ordinal), "sync --from-csproj did not print the nuget lines for MODULE.bazel:\n" + output);
Expect(!output.Contains("//:packages.lock.json also needs a BUILD.bazel at the workspace root", StringComparison.Ordinal), "sync asked for a root BUILD file after writing one:" + Environment.NewLine + output);

// A second run changes nothing, and once MODULE.bazel has the lines they're not printed again.
Write("MODULE.bazel", string.Join("\n", moduleLines) + "\n");
var before = Directory.GetLastWriteTimeUtc(Path.Combine(root, "lib", "BUILD.bazel"));
var lockBefore = File.GetLastWriteTimeUtc(lockFile);
var rerun = RunSync();
Expect(rerun.Code == 0, "the second sync --from-csproj exited nonzero.");
Expect(File.GetLastWriteTimeUtc(lockFile) == lockBefore, "a second sync --from-csproj rewrote packages.lock.json.");
Expect(!rerun.Output.Contains("use_extension", StringComparison.Ordinal), "sync --from-csproj printed the nuget lines though MODULE.bazel has nuget.from_lock:\n" + rerun.Output);
Expect(Build("lib") == lib && Build("app") == app && Build("app.tests") == tests && Build("flags") == flags && Build("info") == info && Build("json") == json && Build("partial") == partial && Build("mstest") == mstest && Build("multi") == multi && Build("web") == web && Build("blazor") == blazor && Build("worker") == worker && Build("rcl") == rcl, "a second sync --from-csproj changed a BUILD file.");
Expect(File.GetLastWriteTimeUtc(Path.Combine(root, "lib", "BUILD.bazel")) == before, "a second sync --from-csproj rewrote lib/BUILD.bazel.");


// A project added later with a package the lock lacks gets it into the lock, and the locked versions stay.
string newtonsoft = System.Text.Json.JsonDocument.Parse(File.ReadAllText(lockFile)).RootElement.GetProperty("dependencies").EnumerateObject().First().Value.GetProperty("Newtonsoft.Json").GetProperty("resolved").GetString()!;
Write("added/Added.csproj", """
    <Project Sdk="Microsoft.NET.Sdk">
      <ItemGroup>
        <PackageReference Include="ModelContextProtocol" Version="2.1.0" />
      </ItemGroup>
    </Project>
    """);
Write("added/Added.cs", "public static class Added { }");
var third = RunSync();
var locked = System.Text.Json.JsonDocument.Parse(File.ReadAllText(lockFile)).RootElement.GetProperty("dependencies").EnumerateObject().First().Value;
Expect(third.Code == 0 && Build("added").Contains("\"@nuget//:ModelContextProtocol\"", StringComparison.Ordinal) && locked.TryGetProperty("ModelContextProtocol", out _), "a package added after the lock was written did not get into the lock:\n" + third.Output);
Expect(locked.GetProperty("Newtonsoft.Json").GetProperty("resolved").GetString() == newtonsoft, "restoring the lock again changed a locked version.");

// Rerunning sync --from-csproj on the synced workspace, with every package in the lock, leaves every file it wrote
// and its mtime as it was and restores nothing.
var old = new DateTime(2020, 1, 1, 0, 0, 0, DateTimeKind.Utc);
var files = Directory.EnumerateFiles(root, "BUILD.bazel", new EnumerationOptions { RecurseSubdirectories = true, AttributesToSkip = FileAttributes.ReparsePoint }).Append(lockFile).ToList();
foreach (var file in files)
    File.SetLastWriteTimeUtc(file, old);
var fourth = RunSync();
Expect(fourth.Code == 0 && !fourth.Output.Contains("Restored lockfile", StringComparison.Ordinal) && !Directory.Exists(Path.Combine(root, ".bootstrap-lock")), "a rerun with every package in the lock restored it again:\n" + fourth.Output);
foreach (var file in files)
    Expect(File.GetLastWriteTimeUtc(file) == old, $"a rerun of sync --from-csproj rewrote {Path.GetRelativePath(root, file)}.");
Expect(flags.Contains("additional_compiler_options = [\n        \"-checked+\",\n        \"-warnaserror-:CS0219\",\n    ],", StringComparison.Ordinal), "CheckForOverflowUnderflow or WarningsNotAsErrors was dropped:\n" + flags);
Expect(!flags.Contains("-warnaserror-:NU", StringComparison.Ordinal), "SDK NuGet audit codes leaked into additional_compiler_options:\n" + flags);
Expect(flags.Contains("additional_files = [\"data.txt\"],", StringComparison.Ordinal), "AdditionalFiles was dropped:\n" + flags);
Expect(flags.Contains("editorconfig_files = [\".editorconfig\"],", StringComparison.Ordinal), "EditorConfigFiles was dropped:\n" + flags);
Expect(output.Contains("flags/Flags.csproj: Reference Legacy (vendor/Legacy.dll) is a DLL reference. Add a csharp_import target by hand.", StringComparison.Ordinal), "Reference with HintPath was not reported:\n" + output);

// A root-level .csproj ignores bazel-* convenience symlinks that bazel run creates before sync starts.
var rootWs = Path.Combine(Environment.GetEnvironmentVariable("TEST_TMPDIR") ?? Path.GetTempPath(), "root_csproj_ws");
var fakeOutputBase = Path.Combine(Environment.GetEnvironmentVariable("TEST_TMPDIR") ?? Path.GetTempPath(), "fake_output_base");
Directory.CreateDirectory(rootWs);
Directory.CreateDirectory(Path.Combine(fakeOutputBase, "external", "rules_csharp+", "src"));
File.WriteAllText(Path.Combine(fakeOutputBase, "external", "rules_csharp+", "src", "Leaked.cs"), "public class Leaked { }");
File.WriteAllText(Path.Combine(fakeOutputBase, "external", "rules_csharp+", "src", "Leaked.resx"), "<root />");
Directory.CreateSymbolicLink(Path.Combine(rootWs, "bazel-bin"), fakeOutputBase);
File.WriteAllText(Path.Combine(rootWs, "RootApp.csproj"), """
    <Project Sdk="Microsoft.NET.Sdk">
      <PropertyGroup>
        <OutputType>Exe</OutputType>
        <TargetFramework>net10.0</TargetFramework>
      </PropertyGroup>
    </Project>
    """);
File.WriteAllText(Path.Combine(rootWs, "Program.cs"), "System.Console.WriteLine(\"ok\");");
var rootPsi = new ProcessStartInfo(sync) { UseShellExecute = false, RedirectStandardOutput = true, RedirectStandardError = true };
rootPsi.ArgumentList.Add("--from-csproj");
rootPsi.ArgumentList.Add($"--workspace={rootWs}");
rootPsi.Environment.Remove("DOTNET_ROOT");
rootPsi.Environment["DOTNET_CLI_HOME"] = home;
rootPsi.Environment["NUGET_PACKAGES"] = Path.Combine(home, "packages");
rootPsi.Environment["HOME"] = home;
rootPsi.Environment["USERPROFILE"] = home;
rootPsi.Environment["APPDATA"] = home;
rootPsi.Environment["LOCALAPPDATA"] = home;
rootPsi.Environment["ProgramFiles"] = home;
rootPsi.Environment["ProgramFiles(x86)"] = home;
rootPsi.Environment["DOTNET_NOLOGO"] = "1";
rootPsi.Environment["DOTNET_CLI_TELEMETRY_OPTOUT"] = "1";
using (var rp = Process.Start(rootPsi)!)
{
    var rErr = rp.StandardError.ReadToEndAsync();
    string rOut = rp.StandardOutput.ReadToEnd();
    rp.WaitForExit();
    Console.Write(rOut);
    Console.Error.Write(rErr.Result);
    Expect(rp.ExitCode == 0, "root .csproj sync --from-csproj exited nonzero.");
    Expect(!rOut.Contains("Leaked", StringComparison.Ordinal), "root .csproj sync reported files under bazel-bin:\n" + rOut);
}
var rootBuild = File.ReadAllText(Path.Combine(rootWs, "BUILD.bazel"));
Expect(rootBuild.Contains("srcs = glob([\"**/*.cs\"], exclude = [\"bin/**\", \"obj/**\"]),", StringComparison.Ordinal), "root .csproj did not emit default glob:\n" + rootBuild);
Expect(!rootBuild.Contains("bazel-bin", StringComparison.Ordinal) && !rootBuild.Contains("Leaked", StringComparison.Ordinal), "root .csproj leaked bazel-bin paths:\n" + rootBuild);

// Like the RealWorld Conduit app, projects get the repository root's .editorconfig automatically.
// Shared analyzer configs can also be named in Directory.Build.props.
var configWs = Path.Combine(Environment.GetEnvironmentVariable("TEST_TMPDIR") ?? Path.GetTempPath(), "analyzer_config_ws");
void WriteConfigWorkspace(string path, string text)
{
    Directory.CreateDirectory(Path.GetDirectoryName(Path.Combine(configWs, path))!);
    File.WriteAllText(Path.Combine(configWs, path), text);
}
WriteConfigWorkspace("MODULE.bazel", "");
WriteConfigWorkspace(".editorconfig", """
    root = true

    [*.cs]
    dotnet_diagnostic.CA2200.severity = none
    """);
WriteConfigWorkspace(".globalconfig", "is_global = true\ndotnet_diagnostic.CA1822.severity = none");
WriteConfigWorkspace("shared/analyzers.globalconfig", "is_global = true\ndotnet_diagnostic.CA1062.severity = none");
WriteConfigWorkspace("Directory.Build.props", """
    <Project>
      <PropertyGroup>
        <TargetFramework>net10.0</TargetFramework>
      </PropertyGroup>
      <ItemGroup Condition="'$(MSBuildProjectName)' == 'Conduit'">
        <GlobalAnalyzerConfigFiles Include="$(MSBuildThisFileDirectory)shared/analyzers.globalconfig" />
        <EditorConfigFiles Include="$(MSBuildThisFileDirectory)../analyzer_config_outside.editorconfig" />
      </ItemGroup>
    </Project>
    """);
File.WriteAllText(Path.Combine(Path.GetDirectoryName(configWs)!, "analyzer_config_outside.editorconfig"), "root = true");
WriteConfigWorkspace("src/Conduit/Conduit.csproj", """<Project Sdk="Microsoft.NET.Sdk.Web" />""");
WriteConfigWorkspace("src/Conduit/Program.cs", "public static class Program { }");
WriteConfigWorkspace("src/Conduit/Features/.editorconfig", "[*.cs]\nindent_size = 2");
WriteConfigWorkspace("src/Conduit/Features/Feature.cs", "public static class Feature { }");
WriteConfigWorkspace("src/Other/Other.csproj", """
    <Project Sdk="Microsoft.NET.Sdk">
      <PropertyGroup>
        <DiscoverEditorConfigFiles>false</DiscoverEditorConfigFiles>
        <DiscoverGlobalAnalyzerConfigFiles>false</DiscoverGlobalAnalyzerConfigFiles>
      </PropertyGroup>
    </Project>
    """);
WriteConfigWorkspace("src/Other/Other.cs", "public static class Other { }");
var configSync = RunSync(configWs);
Expect(configSync.Code == 0, "sync --from-csproj with shared analyzer configs exited nonzero.");
var conduit = File.ReadAllText(Path.Combine(configWs, "src/Conduit/BUILD.bazel"));
foreach (var config in new[] { "//:.editorconfig", "//:.globalconfig", "//:shared/analyzers.globalconfig", "Features/.editorconfig" })
    Expect(conduit.Contains("\"" + config + "\"", StringComparison.Ordinal), $"sync dropped analyzer config {config}:\n{conduit}");
Expect(!conduit.Contains("analyzer_config_outside", StringComparison.Ordinal), "sync imported an analyzer config from outside the workspace:\n" + conduit);
Expect(configSync.Output.Contains("analyzer_config_outside.editorconfig is outside the package", StringComparison.Ordinal), "sync did not report the analyzer config outside the workspace:\n" + configSync.Output);
var otherConfig = File.ReadAllText(Path.Combine(configWs, "src/Other/BUILD.bazel"));
Expect(!otherConfig.Contains("editorconfig_files", StringComparison.Ordinal), "sync ignored disabled analyzer config discovery:\n" + otherConfig);
var configRoot = File.ReadAllText(Path.Combine(configWs, "BUILD.bazel"));
Expect(configRoot == "exports_files([\n        \".editorconfig\",\n        \".globalconfig\",\n        \"shared/analyzers.globalconfig\",\n    ])\n", "sync did not export the shared analyzer configs:\n" + configRoot);

// Reduced from dotnet new grpc, plus a library that only compiles protobuf messages.
var protoWs = Path.Combine(Environment.GetEnvironmentVariable("TEST_TMPDIR") ?? Path.GetTempPath(), "proto_sync_ws");
void WriteProtoWorkspace(string path, string text)
{
    Directory.CreateDirectory(Path.GetDirectoryName(Path.Combine(protoWs, path))!);
    File.WriteAllText(Path.Combine(protoWs, path), text);
}
WriteProtoWorkspace("MODULE.bazel", "bazel_dep(name = \"rules_csharp\", version = \"0.14.0\")\n");
WriteProtoWorkspace("GrpcService/GrpcService.csproj", """
    <Project Sdk="Microsoft.NET.Sdk.Web">
      <PropertyGroup>
        <TargetFramework>net10.0</TargetFramework>
      </PropertyGroup>
      <ItemGroup>
        <Protobuf Include="Protos\greet.proto" GrpcServices="Server" />
        <Protobuf Include="Protos\ignored.proto" ProtoCompile="False" />
        <PackageReference Include="Grpc.AspNetCore" Version="2.64.0" />
      </ItemGroup>
    </Project>
    """);
WriteProtoWorkspace("GrpcService/Program.cs", "WebApplication.CreateBuilder(args).Build().Run();");
WriteProtoWorkspace("GrpcService/Protos/greet.proto", "syntax = \"proto3\"; service Greeter { rpc SayHello (Hello) returns (Hello); } message Hello {}");
WriteProtoWorkspace("GrpcService/Protos/ignored.proto", "syntax = \"proto3\";");
WriteProtoWorkspace("Messages.csproj", """
    <Project Sdk="Microsoft.NET.Sdk">
      <PropertyGroup>
        <TargetFramework>net10.0</TargetFramework>
        <EnableDefaultCompileItems>false</EnableDefaultCompileItems>
      </PropertyGroup>
      <ItemGroup>
        <Protobuf Include="money.proto" GrpcServices="None" />
        <Protobuf Include="order.proto" GrpcServices="None" />
        <Protobuf Include="../outside.proto" />
        <Compile Include="Messages.cs" />
        <PackageReference Include="Google.Protobuf" Version="3.27.0" />
      </ItemGroup>
    </Project>
    """);
WriteProtoWorkspace("Messages.cs", "class Messages {}");
WriteProtoWorkspace("money.proto", "syntax = \"proto3\"; message Money {}");
WriteProtoWorkspace("order.proto", "syntax = \"proto3\"; import \"money.proto\"; message Order { Money money = 1; }");
var protoSync = RunSync(protoWs);
Expect(protoSync.Code == 0, "sync --from-csproj with Protobuf items exited nonzero.");
var grpcBuild = File.ReadAllText(Path.Combine(protoWs, "GrpcService", "BUILD.bazel"));
var expectedGrpc = """
    load("@protobuf//bazel:proto_library.bzl", "proto_library")
    load("@rules_csharp//csharp:defs.bzl", "csharp_binary")
    load("@rules_csharp_proto//csharp:defs.bzl", "csharp_proto_sources")

    proto_library(
        name = "GrpcService_proto",
        srcs = ["Protos/greet.proto"],
        strip_import_prefix = "",
    )

    csharp_proto_sources(
        name = "GrpcService_cs_proto",
        grpc = True,
        proto = ":GrpcService_proto",
    )

    csharp_binary(
        name = "GrpcService",
        srcs = glob(["**/*.cs"], exclude = ["bin/**", "obj/**"]) + [":GrpcService_cs_proto"],
    """ + "\n";
expectedGrpc = expectedGrpc.Replace("\r\n", "\n");
var grpcNormalized = grpcBuild.Replace("\r\n", "\n");
Expect(grpcNormalized.StartsWith(expectedGrpc, StringComparison.Ordinal), "the grpc project's Protobuf item did not write proto_library and csharp_proto_sources for the project's srcs:\n" + grpcBuild + protoSync.Output);
Expect(grpcNormalized.Contains("    deps = [\"@nuget//:Grpc.AspNetCore\"],", StringComparison.Ordinal), "the grpc project's csharp_binary did not keep only its package dependencies:\n" + grpcBuild);
var messagesBuild = File.ReadAllText(Path.Combine(protoWs, "BUILD.bazel"));
var expectedMessages = """
    load("@protobuf//bazel:proto_library.bzl", "proto_library")
    load("@rules_csharp//csharp:defs.bzl", "csharp_library")
    load("@rules_csharp_proto//csharp:defs.bzl", "csharp_proto_sources")

    proto_library(
        name = "Messages_proto",
        srcs = [
            "money.proto",
            "order.proto",
        ],
    )

    csharp_proto_sources(
        name = "Messages_cs_proto",
        proto = ":Messages_proto",
    )

    csharp_library(
        name = "Messages",
        srcs = [
            "Messages.cs",
            ":Messages_cs_proto",
        ],
    """ + "\n";
expectedMessages = expectedMessages.Replace("\r\n", "\n");
Expect(messagesBuild.StartsWith(expectedMessages, StringComparison.Ordinal), "GrpcServices None did not write csharp_proto_sources for the project's srcs:\n" + messagesBuild + protoSync.Output);
Expect(messagesBuild.Contains("    deps = [\"@nuget//:Google.Protobuf\"],", StringComparison.Ordinal), "the protobuf library did not keep only its package dependencies:\n" + messagesBuild);
Expect(protoSync.Output.Contains("../outside.proto is outside the package, add it by hand.", StringComparison.Ordinal), "a Protobuf item outside the package was not reported:\n" + protoSync.Output);
foreach (var line in new[] { "bazel_dep(name = \"rules_csharp_proto\", version = \"0.14.0\")", "bazel_dep(name = \"protobuf\", version = \"33.4\")" })
    Expect(protoSync.Output.Contains(line, StringComparison.Ordinal), $"sync did not print {line} for MODULE.bazel:\n" + protoSync.Output);
Expect(!output.Contains("rules_csharp_proto", StringComparison.Ordinal), "sync printed proto module lines for projects without Protobuf items:\n" + output);

// MSBuild compiles with PlatformTarget when the project sets it or when a RuntimeIdentifier implies it.
var platformWs = Path.Combine(Environment.GetEnvironmentVariable("TEST_TMPDIR") ?? Path.GetTempPath(), "platform_csproj_ws");
var platformCases = new[]
{
    (Name: "wasm", Props: "<RuntimeIdentifier>browser-wasm</RuntimeIdentifier>", Expected: "anycpu"),
    (Name: "rid", Props: "<RuntimeIdentifier>linux-arm64</RuntimeIdentifier>", Expected: "arm64"),
    (Name: "explicit", Props: "<RuntimeIdentifier>linux-x64</RuntimeIdentifier><PlatformTarget>x86</PlatformTarget>", Expected: "x86"),
    (Name: "plain", Props: "", Expected: ""),
};
File.Copy(Path.Combine(root, "Directory.Build.props"), Path.Combine(Directory.CreateDirectory(platformWs).FullName, "Directory.Build.props"));
foreach (var c in platformCases)
{
    var dir = Directory.CreateDirectory(Path.Combine(platformWs, c.Name)).FullName;
    File.WriteAllText(Path.Combine(dir, c.Name + ".csproj"), $$"""<Project Sdk="Microsoft.NET.Sdk"><PropertyGroup>{{c.Props}}</PropertyGroup></Project>""");
    File.WriteAllText(Path.Combine(dir, "C.cs"), "public class C { }");
}
{
    var platformSync = RunSync(platformWs);
    Expect(platformSync.Code == 0, "sync of projects with a PlatformTarget exited nonzero.");
    foreach (var c in platformCases)
    {
        var build = File.ReadAllText(Path.Combine(platformWs, c.Name, "BUILD.bazel"));
        if (c.Expected == "")
            Expect(!build.Contains("-platform:", StringComparison.Ordinal), c.Name + " got a platform with no PlatformTarget or RuntimeIdentifier: " + build);
        else
            Expect(build.Contains($$"""additional_compiler_options = ["-platform:{{c.Expected}}"],""", StringComparison.Ordinal),
                c.Name + " did not get -platform:" + c.Expected + ": " + build);
    }
}

Console.WriteLine("sync --from-csproj wrote BUILD files that match the projects.");
return 0;
