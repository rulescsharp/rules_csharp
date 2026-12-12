using System;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Security.Cryptography;
using System.Text.Json;
using System.Text.RegularExpressions;
using RulesCsharp.Tests;

string Exe(string name) => name + (OperatingSystem.IsWindows() ? ".exe" : "");
var sync = Runfiles.Find("//csharp:sync", key => key.EndsWith("csharp/" + Exe("sync"), StringComparison.Ordinal));
var fakeBazel = Runfiles.Find(":fake_bazel", key => key.EndsWith("tests/integration/" + Exe("fake_bazel"), StringComparison.Ordinal));
string Description(string name) => Runfiles.Find(name, key => key.EndsWith("tests/integration/" + name, StringComparison.Ordinal));

var tmp = Environment.GetEnvironmentVariable("TEST_TMPDIR") ?? Path.GetTempPath();
var workspace = Path.Combine(tmp, "ws");
var package = Path.Combine(workspace, "tests", "integration");
var bazelArgs = Path.Combine(tmp, "bazel_args.txt");
var outputBase = Path.Combine(tmp, "output_base");
Directory.CreateDirectory(package);

var descriptions = Description("app.csharp_ide.json") + Path.PathSeparator + Description("lib.csharp_ide.json");

int Sync(params string[] args)
{
    var psi = new ProcessStartInfo(sync) { UseShellExecute = false };
    psi.ArgumentList.Add("--workspace=" + workspace);
    psi.ArgumentList.Add("--output_base=" + outputBase);
    psi.ArgumentList.Add("--bazel=" + fakeBazel);
    foreach (var arg in args)
    {
        psi.ArgumentList.Add(arg);
    }
    psi.Environment["FAKE_BAZEL_ARGS"] = bazelArgs;
    psi.Environment["FAKE_BAZEL_DESCRIPTIONS"] = descriptions;
    using var process = Process.Start(psi)!;
    process.WaitForExit();
    return process.ExitCode;
}

void Expect(bool condition, string failure)
{
    if (!condition)
    {
        throw new Exception("FAILED: " + failure);
    }
}

Expect(Sync("//tests/integration:app") == 0, "sync exited nonzero.");

// sync builds the given patterns with the aspect and reads the descriptions from the build events.
var bazel = File.ReadAllLines(bazelArgs);
Expect(bazel[0] == "build", $"bazel was run as {string.Join(" ", bazel)}");
Expect(bazel.Contains("--aspects=@rules_csharp//csharp:ide.bzl%csharp_ide"), "No csharp_ide aspect on the build.");
Expect(bazel.Contains("--output_groups=csharp_ide"), "No csharp_ide output group on the build.");
Expect(bazel[^1] == "//tests/integration:app" && bazel[^2] == "--", "The pattern was not passed to bazel.");

var app = File.ReadAllText(Path.Combine(package, "app.bazel.csproj"));
var lib = File.ReadAllText(Path.Combine(package, "lib.bazel.csproj"));
Console.WriteLine(app);
Console.WriteLine(lib);

void Has(string project, string text) => Expect(project.Contains(text, StringComparison.Ordinal), $"Expected {text} in\n{project}");
Has(app, "<OutputType>Exe</OutputType>");
Has(app, "<TargetFramework>net");
Has(app, "<Compile Include=\"App.cs\" />");
Has(app, "<BazelExecRoot Condition=\"'$(BazelExecRoot)' == ''\">$([MSBuild]::NormalizeDirectory('$(MSBuildThisFileDirectory)../../bazel-ws'))</BazelExecRoot>");
Has(app, "<Import Project=\"Sdk.targets\" Sdk=\"Microsoft.NET.Sdk\" />");
Has(app, "<NuGetLockFilePath>obj/app/packages.lock.json</NuGetLockFilePath>");
Has(app, "<BaseOutputPath>bin/app/</BaseOutputPath>");
Has(lib, "<BaseOutputPath>bin/lib/</BaseOutputPath>");
Has(app, "<Nullable>enable</Nullable>");
Expect(!app.Contains("GenerateAssemblyInfo", StringComparison.Ordinal), "app turns off generated assembly info.");
Expect(!app.Contains("<WarningLevel>", StringComparison.Ordinal), "app sets a WarningLevel instead of the target framework default.");
Expect(!app.Contains("TreatWarningsAsErrors", StringComparison.Ordinal), "app treats warnings as errors.");
Expect(!app.Contains("<NoWarn>", StringComparison.Ordinal), "app has a NoWarn.");

// The output base of this machine is kept out of the project, in obj/<name>/bazel.props.
Expect(!app.Contains("output_base", StringComparison.Ordinal), "The project holds the output base.");
Has(app, "<Import Project=\"obj/app/bazel.props\" Condition=\"Exists('obj/app/bazel.props')\" />");
Has(app, "<BazelExternal Condition=\"'$(BazelExternal)' == ''\">$(BazelExecRoot)external/</BazelExternal>");
Has(File.ReadAllText(Path.Combine(package, "obj", "app", "bazel.props")), "<BazelExternal Condition=\"'$(BazelExternal)' == ''\">" + outputBase.Replace('\\', '/') + "/external/</BazelExternal>");

// NuGet assemblies resolve under the output base, and a source generator package becomes an analyzer.
var hints = app.Split('\n').Where(l => l.Contains("<Reference ", StringComparison.Ordinal)).ToList();
Expect(hints.Any(l => l.Contains("CommandLineParser", StringComparison.OrdinalIgnoreCase) && l.Contains("HintPath=\"$(BazelExternal)", StringComparison.Ordinal)), "No CommandLineParser reference under the output base.");
// lib is referenced through the reference assembly Bazel builds for it, and lib reports that same file as its
// reference output, so the IDE turns the reference into a project reference.
Expect(!app.Contains("<ProjectReference", StringComparison.Ordinal), "app has a project reference.");
var libHint = Regex.Match(app, "<Reference Include=\"lib\" HintPath=\"(\\$\\(BazelExecRoot\\)bazel-out/[^\"]*/lib\\.ref\\.dll)\" />");
Expect(libHint.Success, "lib is not referenced by its reference assembly under the execution root.");
Has(lib, "<TargetRefPath>" + libHint.Groups[1].Value + "</TargetRefPath>");
Has(lib, "<ProduceReferenceAssembly>false</ProduceReferenceAssembly>");
Expect(app.Split('\n').Any(l => l.Contains("<Analyzer Include=\"$(BazelExternal)", StringComparison.Ordinal) && l.Contains("Mapperly", StringComparison.OrdinalIgnoreCase)), "No Mapperly analyzer.");

Has(lib, "<OutputType>Library</OutputType>");
Has(lib, "<Compile Include=\"Lib.cs\" />");
Has(lib, "<Compile Include=\"LibInfo.cs\" />");
Has(lib, "<WarningLevel>4</WarningLevel>");
Has(lib, "<Nullable>disable</Nullable>");
Has(lib, "<GenerateAssemblyInfo>false</GenerateAssemblyInfo>");
Has(lib, "<TreatWarningsAsErrors>true</TreatWarningsAsErrors>");
Has(lib, "<NoWarn>$(NoWarn);CS0618</NoWarn>");
Expect(!lib.Contains("<ProjectReference", StringComparison.Ordinal), "lib has a project reference.");

// One solution at the workspace root lists the projects, sorted and relative, as the .slnx format that SDK 10 writes.
var solutionFile = Path.Combine(workspace, "bazel.slnx");
var expectedSolution = "<Solution>\n  <Project Path=\"tests/integration/app.bazel.csproj\" />\n  <Project Path=\"tests/integration/lib.bazel.csproj\" />\n</Solution>";
Expect(File.ReadAllText(solutionFile).Replace("\r\n", "\n").Trim() == expectedSolution, $"Unexpected bazel.slnx:\n{File.ReadAllText(solutionFile)}");

// A second sync changes nothing, and --check notices a hand edit.
Expect(Sync("--check", "//tests/integration:app") == 0, "--check failed right after sync.");
File.AppendAllText(Path.Combine(package, "lib.bazel.csproj"), "<!-- edited -->\n");
Expect(Sync("--check", "//tests/integration:app") != 0, "--check missed an edited project.");
Expect(Sync("//tests/integration:app") == 0, "sync after an edit exited nonzero.");
File.AppendAllText(solutionFile, "<!-- edited -->\n");
Expect(Sync("--check", "//tests/integration:app") != 0, "--check missed an edited solution.");
Expect(Sync("//tests/integration:app") == 0, "sync after a solution edit exited nonzero.");

// Without patterns sync builds the whole workspace.
Expect(Sync() == 0, "sync without patterns exited nonzero.");
Expect(File.ReadAllLines(bazelArgs)[^1] == "//...", "sync without patterns did not build //....");

// A description that is gone fails sync with a clear error.
descriptions = Path.Combine(tmp, "gone", "tests", "integration", "gone.csharp_ide.json");
Expect(Sync() == 1, "sync did not fail on a missing description.");

// A real restore of a generated project leaves the workspace lock file and props beside it alone.
var dotnetName = Exe("dotnet");
var dotnet = Runfiles.Find("the 10.0.116 SDK dotnet", key => Regex.IsMatch(key, @"^[^/]*[+~]csharp[+~]dotnet_exec_10_0_116_[^/]+/" + Regex.Escape(dotnetName) + "$"));
var lockFile = Path.Combine(package, "packages.lock.json");
var propsFile = Path.Combine(package, "Directory.Packages.props");
// The lock file the nuget extension reads and the props file beside it, in the shape the extension takes.
File.WriteAllText(lockFile, "{\n  \"version\": 2,\n  \"dependencies\": {\n    \"net8.0\": {\n      \"Serilog\": {\n        \"type\": \"Direct\",\n        \"requested\": \"[3.1.1, )\",\n        \"resolved\": \"3.1.1\",\n        \"contentHash\": \"x\"\n      }\n    }\n  }\n}\n");
File.WriteAllText(propsFile, "<Project>\n  <ItemGroup>\n    <PackageVersion Include=\"Serilog\" Version=\"3.1.1\" />\n  </ItemGroup>\n</Project>\n");
// No NuGet source, so restore cannot reach the network.
File.WriteAllText(Path.Combine(workspace, "NuGet.Config"), "<configuration>\n  <packageSources>\n    <clear />\n  </packageSources>\n</configuration>\n");
string Hash(string path) => Convert.ToHexString(SHA256.HashData(File.ReadAllBytes(path)));
var lockBefore = Hash(lockFile);
var propsBefore = Hash(propsFile);

// NuGet on Windows finds its user and machine-wide config folders through APPDATA and ProgramFiles,
// which a Bazel test doesn't inherit, so those point at a private home too.
var home = Path.Combine(tmp, "home");
(int ExitCode, string Output) Dotnet(params string[] args)
{
    var psi = new ProcessStartInfo(dotnet) { UseShellExecute = false, WorkingDirectory = package, RedirectStandardOutput = true };
    foreach (var arg in args)
    {
        psi.ArgumentList.Add(arg);
    }
    psi.Environment["DOTNET_ROOT"] = Path.GetDirectoryName(dotnet)!;
    psi.Environment["DOTNET_MULTILEVEL_LOOKUP"] = "0";
    psi.Environment["DOTNET_NOLOGO"] = "1";
    psi.Environment["DOTNET_CLI_TELEMETRY_OPTOUT"] = "1";
    psi.Environment["DOTNET_SKIP_FIRST_TIME_EXPERIENCE"] = "1";
    psi.Environment["DOTNET_CLI_UI_LANGUAGE"] = "en";
    psi.Environment["DOTNET_CLI_HOME"] = home;
    psi.Environment["NUGET_PACKAGES"] = Path.Combine(home, "packages");
    foreach (var name in new[] { "HOME", "USERPROFILE", "APPDATA", "LOCALAPPDATA", "ProgramFiles", "ProgramFiles(x86)" })
        psi.Environment[name] = home;
    using var process = Process.Start(psi)!;
    var output = process.StandardOutput.ReadToEnd();
    process.WaitForExit();
    Console.WriteLine(output);
    return (process.ExitCode, output);
}

Expect(Dotnet("restore", solutionFile).ExitCode == 0, "dotnet restore of the generated projects exited nonzero.");
Expect(Hash(lockFile) == lockBefore, "dotnet restore rewrote packages.lock.json.");
Expect(Hash(propsFile) == propsBefore, "dotnet restore rewrote Directory.Packages.props.");
Expect(File.Exists(Path.Combine(package, "obj", "app", "packages.lock.json")) || File.Exists(Path.Combine(package, "obj", "app", "project.assets.json")), "dotnet restore wrote nothing under obj/app/.");

// An IDE builds the generated projects with the SDK. Their sources are in the workspace and their NuGet
// assemblies and analyzers under the output base, so both get the files the descriptions name.
foreach (var description in new[] { "app.csharp_ide.json", "lib.csharp_ide.json" })
{
    using var json = JsonDocument.Parse(File.ReadAllText(Description(description)));
    foreach (var path in json.RootElement.GetProperty("sources").EnumerateArray().Select(e => e.GetString()!))
    {
        File.Copy(Runfiles.Find(path, key => key == "_main/" + path), Path.Combine(workspace, path), overwrite: true);
    }
    var external = new[] { "references", "analyzers" }
        .SelectMany(field => json.RootElement.GetProperty(field).EnumerateArray().Select(e => e.GetString()!))
        .Where(p => p.StartsWith("external/", StringComparison.Ordinal));
    foreach (var path in external)
    {
        var staged = Path.Combine(outputBase, path);
        Directory.CreateDirectory(Path.GetDirectoryName(staged)!);
        File.Copy(Runfiles.Find(path, key => key == path["external/".Length..]), staged, overwrite: true);
    }
    // Main repository reference assemblies are under bazel-out in the execution root, which the workspace links as bazel-ws.
    var built = json.RootElement.GetProperty("references").EnumerateArray().Select(e => e.GetString()!)
        .Where(p => p.StartsWith("bazel-out/", StringComparison.Ordinal));
    foreach (var path in built)
    {
        var staged = Path.Combine(workspace, "bazel-ws", path);
        Directory.CreateDirectory(Path.GetDirectoryName(staged)!);
        var shortPath = "_main/" + string.Join('/', path.Split('/')[3..]);
        File.Copy(Runfiles.Find(path, key => key == shortPath), staged, overwrite: true);
    }
}
// No build servers, so nothing outlives the test or holds its output open. The solution builds both projects.
var build = Dotnet("build", solutionFile, "--no-restore", "-tl:off", "-nodeReuse:false", "-p:UseSharedCompilation=false");
Expect(build.ExitCode == 0, "dotnet build of the generated projects exited nonzero.");
Expect(!Regex.IsMatch(build.Output, @"\b(error|warning) [A-Z]+[0-9]+\b"), "dotnet build of the generated projects reported diagnostics.");
Expect(build.Output.Contains("0 Warning(s)", StringComparison.Ordinal) && build.Output.Contains("0 Error(s)", StringComparison.Ordinal), "dotnet build did not report 0 warnings and 0 errors.");
// The solution builds lib once.
Expect(Regex.Matches(build.Output, @"^\s*lib\.bazel -> ", RegexOptions.Multiline).Count == 1, "dotnet build of the solution built lib more than once.");
// Each project in a directory builds into its own bin folder, so app and lib never overwrite each other.
Expect(File.Exists(Path.Combine(package, "bin", "app", "Debug", "net10.0", "app.dll")), "dotnet build wrote no bin/app/Debug/net10.0/app.dll.");
Expect(File.Exists(Path.Combine(package, "bin", "lib", "Debug", "net10.0", "lib.dll")), "dotnet build wrote no bin/lib/Debug/net10.0/lib.dll.");
Expect(!Directory.Exists(Path.Combine(package, "bin", "Debug")), "dotnet build wrote to the shared bin/Debug.");

// What a design-time build of app resolves for lib is the path lib reports as TargetRefPath, which is what
// Roslyn matches to convert the metadata reference into a project reference.
var libRef = Dotnet("msbuild", Path.Combine(package, "lib.bazel.csproj"), "-getProperty:TargetRefPath", "-nodeReuse:false");
Expect(libRef.ExitCode == 0, "dotnet msbuild -getProperty:TargetRefPath of lib exited nonzero.");
var appRefs = Dotnet("msbuild", Path.Combine(package, "app.bazel.csproj"), "-t:ResolveAssemblyReferences", "-getItem:ReferencePath", "-nodeReuse:false");
Expect(appRefs.ExitCode == 0, "dotnet msbuild -getItem:ReferencePath of app exited nonzero.");
using (var refs = JsonDocument.Parse(appRefs.Output))
{
    var resolved = refs.RootElement.GetProperty("Items").GetProperty("ReferencePath").EnumerateArray()
        .Select(e => e.GetProperty("Identity").GetString()!)
        .Where(p => p.EndsWith("lib.ref.dll", StringComparison.Ordinal)).ToList();
    Expect(resolved.Count == 1, $"app resolves {resolved.Count} lib.ref.dll references.");
    Expect(Path.IsPathFullyQualified(libRef.Output.Trim()), $"lib reports TargetRefPath {libRef.Output.Trim()}, not a full path.");
    Expect(string.Equals(Path.GetFullPath(libRef.Output.Trim()), resolved[0], StringComparison.OrdinalIgnoreCase), $"lib reports TargetRefPath {libRef.Output.Trim()} but app references {resolved[0]}.");
    Expect(File.Exists(resolved[0]), $"{resolved[0]} does not exist.");
}

// The project of a Razor library compiles its components with the Razor source generator, in the root namespace
// of the Bazel build, so a C# source that uses a component builds.
workspace = Path.Combine(tmp, "razor_ws");
var razorPackage = Path.Combine(workspace, "tests", "integration");
Directory.CreateDirectory(razorPackage);
File.WriteAllText(Path.Combine(workspace, "NuGet.Config"), "<configuration>\n  <packageSources>\n    <clear />\n  </packageSources>\n</configuration>\n");
descriptions = Description("razor_lib.csharp_ide.json");
Expect(Sync("//tests/integration:razor_lib") == 0, "sync of razor_lib exited nonzero.");
var razorProject = Path.Combine(razorPackage, "razor_lib.bazel.csproj");
var razor = File.ReadAllText(razorProject);
Console.WriteLine(razor);
Has(razor, "<Import Project=\"Sdk.targets\" Sdk=\"Microsoft.NET.Sdk.Web\" />");
Has(razor, "<Compile Include=\"Use.cs\" />");
Has(razor, "<Content Include=\"Hello.razor\" />");
Has(razor, "<Content Include=\"_Imports.razor\" />");
Expect(!razor.Contains("<Compile Include=\"Hello.razor\"", StringComparison.Ordinal), "razor_lib compiles Hello.razor as C#.");
using (var json = JsonDocument.Parse(File.ReadAllText(descriptions)))
{
    foreach (var field in new[] { "sources", "razor_sources" })
    {
        foreach (var path in json.RootElement.GetProperty(field).EnumerateArray().Select(e => e.GetString()!))
        {
            File.Copy(Runfiles.Find(path, key => key == "_main/" + path), Path.Combine(workspace, path), overwrite: true);
        }
    }
}
// The Web SDK also restores the Microsoft.AspNetCore.App.Internal.Assets package for a project with components, which
// holds only the framework scripts that a browser loads, and this restore has no NuGet source.
Expect(Dotnet("restore", razorProject, "-p:RequiresAspNetWebAssets=false").ExitCode == 0, "dotnet restore of razor_lib exited nonzero.");
var razorBuild = Dotnet("build", razorProject, "--no-restore", "-p:RequiresAspNetWebAssets=false", "-tl:off", "-nodeReuse:false", "-p:UseSharedCompilation=false");
Expect(razorBuild.ExitCode == 0, "dotnet build of razor_lib exited nonzero.");
Expect(!Regex.IsMatch(razorBuild.Output, @"\b(error|warning) [A-Z]+[0-9]+\b"), "dotnet build of razor_lib reported diagnostics.");
Expect(File.Exists(Path.Combine(razorPackage, "bin", "razor_lib", "Debug", "net10.0", "RazorLib.dll")), "dotnet build wrote no bin/razor_lib/Debug/net10.0/RazorLib.dll.");

Console.WriteLine("Projects generated from the build graph verified.");
return 0;
