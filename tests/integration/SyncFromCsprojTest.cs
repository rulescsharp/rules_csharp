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
        <Using Include="System.Math" Static="True" />
        <Using Include="System.Text.StringBuilder" Alias="SB" />
      </ItemGroup>
    </Project>
    """);
Write("flags/Flags.cs", "public static class Flags { }");
Write("web/Web.csproj", """
    <Project Sdk="Microsoft.NET.Sdk.Web">
      <PropertyGroup>
        <ImplicitUsings>enable</ImplicitUsings>
        <Nullable>enable</Nullable>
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
// A project with only TargetFrameworks is evaluated for its first framework, which has the Compile items.
Write("multi/Directory.Build.props", "<Project />");
Write("multi/Multi.csproj", """
    <Project Sdk="Microsoft.NET.Sdk">
      <PropertyGroup>
        <TargetFrameworks>net8.0;net10.0</TargetFrameworks>
      </PropertyGroup>
    </Project>
    """);
Write("multi/Multi.cs", "public static class Multi { }");
// A package that already has a BUILD file is left alone.
Write("kept/Kept.csproj", """<Project Sdk="Microsoft.NET.Sdk" />""");
Write("kept/BUILD", "# hand written\n");

Directory.CreateDirectory(Path.Combine(root, "out"));
// A link back to the workspace, like the one --symlink_prefix=out/ makes, is not walked.
Directory.CreateSymbolicLink(Path.Combine(root, "out", "ws"), root);

(int Code, string Output) RunSync()
{
    var psi = new ProcessStartInfo(sync) { UseShellExecute = false, RedirectStandardOutput = true, RedirectStandardError = true };
    psi.ArgumentList.Add("--from-csproj");
    psi.ArgumentList.Add($"--workspace={root}");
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
Expect(written.SequenceEqual(new[] { "app.tests/BUILD.bazel", "app/BUILD.bazel", "blazor/BUILD.bazel", "flags/BUILD.bazel", "info/BUILD.bazel", "json/BUILD.bazel", "lib/BUILD.bazel", "mstest/BUILD.bazel", "multi/BUILD.bazel", "partial/BUILD.bazel", "props/BUILD.bazel", "std/BUILD.bazel", "web/BUILD.bazel", "win/BUILD.bazel", "worker/BUILD.bazel" }), "sync wrote other BUILD files: " + string.Join(", ", written));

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

// MSTest sets IsTestProject in package props that only a restore imports, so the package itself marks the test.
var mstest = Build("mstest");
Expect(mstest.Contains("csharp_test(\n    name = \"MSTest.Tests\",", StringComparison.Ordinal) && mstest.Contains("target_type = \"library\"", StringComparison.Ordinal), "the MSTest project is not a library csharp_test:\n" + mstest);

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
Expect(multi.Contains("glob([\"**/*.cs\"], exclude = [\"bin/**\", \"obj/**\"])", StringComparison.Ordinal) && multi.Contains("target_framework = \"net8.0\"", StringComparison.Ordinal), "the multi-targeted project did not get the default glob and its first framework:\n" + multi);
Expect(output.Contains("multi/Multi.csproj targets net8.0;net10.0, wrote net8.0 only.", StringComparison.Ordinal), "the other target frameworks were not reported:\n" + output);
var web = Build("web");
Expect(web.Contains("sdk = \"Microsoft.NET.Sdk.Web\"", StringComparison.Ordinal) && !web.Contains("implicit_usings", StringComparison.Ordinal), "the Web SDK did not become sdk:\n" + web);
Expect(web.Contains("usings = [\"System.Text\"]", StringComparison.Ordinal), "usings should hold only System.Text, without the SDK's implicit usings and repeats:\n" + web);
Expect(!web.Contains("nullable", StringComparison.Ordinal), "Nullable enable is the default but was written:\n" + web);
Expect(web.Contains("srcs = glob([\"**/*.cs\", \"**/*.cshtml\", \"**/*.razor\"], exclude = [\"bin/**\", \"obj/**\"])", StringComparison.Ordinal) && !output.Contains("web/Web.csproj: Content", StringComparison.Ordinal), "the Web SDK's Razor files did not go into srcs:\n" + web + output);
var blazor = Build("blazor");
Expect(blazor.Contains("srcs = glob([\"**/*.cs\", \"**/*.razor\"], exclude = [\"bin/**\", \"obj/**\"])", StringComparison.Ordinal), "a Blazor app's glob should name only .cs and .razor:\n" + blazor);
var json = Build("json");
Expect(!json.Contains("usings", StringComparison.Ordinal), "System.Net.Http.Json on net11.0 comes from implicit_usings, so it doesn't belong in usings:\n" + json);
var worker = Build("worker");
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
Expect(output.Contains("//:packages.lock.json also needs a BUILD.bazel at the workspace root", StringComparison.Ordinal), "sync --from-csproj did not say the lock file needs a root BUILD file:\n" + output);

// A second run changes nothing, and once MODULE.bazel has the lines they're not printed again.
Write("MODULE.bazel", string.Join("\n", moduleLines) + "\n");
var before = Directory.GetLastWriteTimeUtc(Path.Combine(root, "lib", "BUILD.bazel"));
var lockBefore = File.GetLastWriteTimeUtc(lockFile);
var rerun = RunSync();
Expect(rerun.Code == 0, "the second sync --from-csproj exited nonzero.");
Expect(File.GetLastWriteTimeUtc(lockFile) == lockBefore, "a second sync --from-csproj rewrote packages.lock.json.");
Expect(!rerun.Output.Contains("use_extension", StringComparison.Ordinal), "sync --from-csproj printed the nuget lines though MODULE.bazel has nuget.from_lock:\n" + rerun.Output);
Expect(Build("lib") == lib && Build("app") == app && Build("app.tests") == tests && Build("flags") == flags && Build("info") == info && Build("json") == json && Build("partial") == partial && Build("mstest") == mstest && Build("multi") == multi && Build("web") == web && Build("blazor") == blazor && Build("worker") == worker, "a second sync --from-csproj changed a BUILD file.");
Expect(File.GetLastWriteTimeUtc(Path.Combine(root, "lib", "BUILD.bazel")) == before, "a second sync --from-csproj rewrote lib/BUILD.bazel.");

Console.WriteLine("sync --from-csproj wrote BUILD files that match the projects.");
return 0;
