using System;
using System.Collections.Generic;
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

int Sync(params string[] args) => SyncIn(workspace, outputBase, args);

int SyncIn(string syncWorkspace, string syncOutputBase, params string[] args)
{
    var psi = new ProcessStartInfo(sync) { UseShellExecute = false };
    psi.ArgumentList.Add("--workspace=" + syncWorkspace);
    psi.ArgumentList.Add("--output_base=" + syncOutputBase);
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
Has(app, "<BazelExecRoot Condition=\"'$(BazelExecRoot)' == ''\">$([MSBuild]::NormalizeDirectory('$(MSBuildThisFileDirectory)../../'))</BazelExecRoot>");
Expect(!app.Contains("bazel-ws", StringComparison.Ordinal), "The project holds the checkout directory name.");
Has(app, "<Import Project=\"Sdk.targets\" Sdk=\"Microsoft.NET.Sdk\" />");
Has(app, "<NuGetLockFilePath>$(BaseIntermediateOutputPath)packages.lock.json</NuGetLockFilePath>");
Has(app, "<BaseOutputPath Condition=\"'$(BaseOutputPath)' == ''\">bin/app/</BaseOutputPath>");
Has(lib, "<BaseOutputPath Condition=\"'$(BaseOutputPath)' == ''\">bin/lib/</BaseOutputPath>");
Has(File.ReadAllText(Path.Combine(package, "obj", "app", "bazel.props")), "<BaseIntermediateOutputPath>" + outputBase.Replace('\\', '/') + "/csharp_ide/tests/integration/app/obj/</BaseIntermediateOutputPath>");
Has(app, "<Nullable>enable</Nullable>");
// Every project compiles the assembly info Bazel generated.
Has(app, "<GenerateAssemblyInfo>false</GenerateAssemblyInfo>");
Has(app, "<GenerateTargetFrameworkAttribute>false</GenerateTargetFrameworkAttribute>");
Has(app, "<RuntimeHostConfigurationOption Include=\"System.Globalization.Invariant\" Value=\"true\" />");
Expect(!app.Contains("<WarningLevel>", StringComparison.Ordinal), "app sets a WarningLevel instead of the target framework default.");
Expect(!app.Contains("TreatWarningsAsErrors", StringComparison.Ordinal), "app treats warnings as errors.");
Expect(!app.Contains("<NoWarn>", StringComparison.Ordinal), "app has a NoWarn.");

// The output base of this machine is kept out of the project, in obj/<name>/bazel.props.
Expect(!app.Contains("output_base", StringComparison.Ordinal), "The project holds the output base.");
Has(app, "<Import Project=\"obj/app/bazel.props\" Condition=\"Exists('obj/app/bazel.props')\" />");
Has(app, "<BazelExternal Condition=\"'$(BazelExternal)' == ''\">$(BazelExecRoot)external/</BazelExternal>");
Has(File.ReadAllText(Path.Combine(package, "obj", "app", "bazel.props")), "<BazelExternal Condition=\"'$(BazelExternal)' == ''\">" + outputBase.Replace('\\', '/') + "/external/</BazelExternal>");
Has(File.ReadAllText(Path.Combine(package, "obj", "app", "bazel.props")), "<BazelExecRoot Condition=\"'$(BazelExecRoot)' == ''\">" + outputBase.Replace('\\', '/') + "/execroot/_main/</BazelExecRoot>");

// Paths under bazel-out and the output base differ by machine, so they are in obj/<name>/bazel.props too.
var appBuilt = File.ReadAllText(Path.Combine(package, "obj", "app", "bazel.props"));
var libBuilt = File.ReadAllText(Path.Combine(package, "obj", "lib", "bazel.props"));
Has(appBuilt, "/app.AssemblyInfo.g.cs\" />");
Expect(!app.Contains("bazel-out", StringComparison.Ordinal) && !app.Contains("HintPath", StringComparison.Ordinal) && !lib.Contains("TargetRefPath", StringComparison.Ordinal), "A project holds a path under bazel-out or the output base.");
// NuGet assemblies resolve under the output base, and a source generator package becomes an analyzer.
var hints = appBuilt.Split('\n').Where(l => l.Contains("<Reference ", StringComparison.Ordinal)).ToList();
Expect(hints.Any(l => l.Contains("CommandLineParser", StringComparison.OrdinalIgnoreCase) && l.Contains("HintPath=\"$(BazelExternal)", StringComparison.Ordinal)), "No CommandLineParser reference under the output base.");
// lib is referenced through the reference assembly Bazel builds for it, and lib reports that same file as its
// reference output, so the IDE turns the reference into a project reference.
Expect(!app.Contains("<ProjectReference", StringComparison.Ordinal), "app has a project reference.");
var libHint = Regex.Match(appBuilt, "<Reference Include=\"lib\" HintPath=\"(\\$\\(BazelExecRoot\\)bazel-out/[^\"]*/lib\\.ref\\.dll)\" />");
Expect(libHint.Success, "lib is not referenced by its reference assembly under the execution root.");
Has(libBuilt, "<TargetRefPath>" + libHint.Groups[1].Value + "</TargetRefPath>");
Has(lib, "<ProduceReferenceAssembly>false</ProduceReferenceAssembly>");
Expect(appBuilt.Split('\n').Any(l => l.Contains("<Analyzer Include=\"$(BazelExternal)", StringComparison.Ordinal) && l.Contains("Mapperly", StringComparison.OrdinalIgnoreCase)), "No Mapperly analyzer.");

Has(lib, "<OutputType>Library</OutputType>");
Has(lib, "<Compile Include=\"Lib.cs\" />");
Has(lib, "<Compile Include=\"LibInfo.cs\" />");
Has(lib, "<WarningLevel>4</WarningLevel>");
Has(lib, "<Nullable>disable</Nullable>");
Has(lib, "<GenerateAssemblyInfo>false</GenerateAssemblyInfo>");
Has(lib, "<TreatWarningsAsErrors>true</TreatWarningsAsErrors>");
Has(lib, "<NoWarn>$(NoWarn);CS0618</NoWarn>");
Expect(!lib.Contains("<ProjectReference", StringComparison.Ordinal), "lib has a project reference.");

// One solution at the workspace root lists the projects, sorted and relative and in a folder per package, as the .slnx
// format that SDK 10 writes.
var solutionFile = Path.Combine(workspace, "bazel.slnx");
var expectedSolution = "<Solution>\n  <Folder Name=\"/tests/integration/\">\n    <Project Path=\"tests/integration/app.bazel.csproj\" />\n    <Project Path=\"tests/integration/lib.bazel.csproj\" />\n  </Folder>\n</Solution>";
Expect(File.ReadAllText(solutionFile).Replace("\r\n", "\n").Trim() == expectedSolution, $"Unexpected bazel.slnx:\n{File.ReadAllText(solutionFile)}");

// A second sync changes nothing, and --check notices a hand edit.
Expect(Sync("--check", "//tests/integration:app") == 0, "--check failed right after sync.");
File.AppendAllText(Path.Combine(package, "lib.bazel.csproj"), "<!-- edited -->\n");
Expect(Sync("--check", "//tests/integration:app") != 0, "--check missed an edited project.");
Expect(Sync("//tests/integration:app") == 0, "sync after an edit exited nonzero.");
File.AppendAllText(solutionFile, "<!-- edited -->\n");
Expect(Sync("--check", "//tests/integration:app") != 0, "--check missed an edited solution.");
Expect(Sync("//tests/integration:app") == 0, "sync after a solution edit exited nonzero.");

// Committed projects stay the same in a checkout with another directory name, output base and configuration.
var clone = Path.Combine(tmp, "other_checkout");
var clonePackage = Path.Combine(clone, "tests", "integration");
Directory.CreateDirectory(clonePackage);
var committed = new[] { "tests/integration/app.bazel.csproj", "tests/integration/lib.bazel.csproj", "bazel.slnx" };
foreach (var file in committed)
    File.Copy(Path.Combine(workspace, file), Path.Combine(clone, file));
var optArgs = new List<string>();
foreach (var name in new[] { "app.csharp_ide.json", "lib.csharp_ide.json" })
{
    var original = File.ReadAllText(Description(name));
    var opt = Regex.Replace(original, "bazel-out/[^/\"]+/", "bazel-out/x64_windows-opt-ST-0123456789ab/");
    Expect(opt != original, $"{name} names no bazel-out configuration.");
    var optFile = Path.Combine(tmp, "opt", name);
    Directory.CreateDirectory(Path.GetDirectoryName(optFile)!);
    File.WriteAllText(optFile, opt);
    optArgs.Add("--project=" + optFile);
}
Expect(SyncIn(clone, Path.Combine(tmp, "other_output_base"), optArgs.ToArray()) == 0, "sync in another checkout exited nonzero.");
foreach (var file in committed)
    Expect(File.ReadAllBytes(Path.Combine(clone, file)).SequenceEqual(File.ReadAllBytes(Path.Combine(workspace, file))), $"sync in another checkout rewrote {file}.");
Has(File.ReadAllText(Path.Combine(clonePackage, "obj", "lib", "bazel.props")), "<TargetRefPath>$(BazelExecRoot)bazel-out/x64_windows-opt-ST-0123456789ab/");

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

// Bazel builds the reference assemblies, generated sources and resources of the main repository under bazel-out,
// which is in the execution root of the output base.
void StageBuilt(JsonElement description)
{
    var built = new[] { "references", "generated_sources", "analyzers", "additional_files", "editorconfig_files" }
        .SelectMany(field => description.GetProperty(field).EnumerateArray().Select(e => e.GetString()!))
        .Concat(description.GetProperty("resources").EnumerateArray().Select(e => e.GetProperty("path").GetString()!))
        .Where(p => p.StartsWith("bazel-out/", StringComparison.Ordinal) && !p.EndsWith("/**/*.cs", StringComparison.Ordinal));
    foreach (var path in built)
    {
        var staged = Path.Combine(outputBase, "execroot", "_main", path);
        Directory.CreateDirectory(Path.GetDirectoryName(staged)!);
        var shortPath = "_main/" + string.Join('/', path.Split('/')[3..]);
        File.Copy(Runfiles.Find(path, key => key == shortPath), staged, overwrite: true);
    }
}

// Everything in the source tree before the IDE restores and builds, which writes only under the output base.
var sourceTree = Directory.EnumerateFiles(workspace, "*", SearchOption.AllDirectories).Select(Path.GetFullPath).ToHashSet();
var copiedSources = new HashSet<string>();
Expect(Dotnet("restore", solutionFile).ExitCode == 0, "dotnet restore of the generated projects exited nonzero.");
Expect(Hash(lockFile) == lockBefore, "dotnet restore rewrote packages.lock.json.");
Expect(Hash(propsFile) == propsBefore, "dotnet restore rewrote Directory.Packages.props.");
var ideObj = Path.Combine(outputBase, "csharp_ide", "tests", "integration", "app", "obj");
Expect(File.Exists(Path.Combine(ideObj, "project.assets.json")), "dotnet restore wrote nothing under the output base.");

// An IDE builds the generated projects with the SDK. Their sources are in the workspace and their NuGet
// assemblies and analyzers under the output base, so both get the files the descriptions name.
foreach (var description in new[] { "app.csharp_ide.json", "lib.csharp_ide.json" })
{
    using var json = JsonDocument.Parse(File.ReadAllText(Description(description)));
    foreach (var path in json.RootElement.GetProperty("sources").EnumerateArray().Select(e => e.GetString()!))
    {
        File.Copy(Runfiles.Find(path, key => key == "_main/" + path), Path.Combine(workspace, path), overwrite: true);
        copiedSources.Add(Path.GetFullPath(Path.Combine(workspace, path)));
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
    StageBuilt(json.RootElement);
}
// No build servers, so nothing outlives the test or holds its output open. The solution builds both projects.
var build = Dotnet("build", solutionFile, "--no-restore", "-tl:off", "-nodeReuse:false", "-p:UseSharedCompilation=false");
Expect(build.ExitCode == 0, "dotnet build of the generated projects exited nonzero.");
Expect(!Regex.IsMatch(build.Output, @"\b(error|warning) [A-Z]+[0-9]+\b"), "dotnet build of the generated projects reported diagnostics.");
Expect(build.Output.Contains("0 Warning(s)", StringComparison.Ordinal) && build.Output.Contains("0 Error(s)", StringComparison.Ordinal), "dotnet build did not report 0 warnings and 0 errors.");
// The solution builds lib once.
Expect(Regex.Matches(build.Output, @"^\s*lib\.bazel -> ", RegexOptions.Multiline).Count == 1, "dotnet build of the solution built lib more than once.");
// Each project in a directory builds into its own bin folder, so app and lib never overwrite each other.
var ideOut = Path.Combine(outputBase, "csharp_ide", "tests", "integration");
Expect(File.Exists(Path.Combine(ideOut, "app", "bin", "Debug", "net10.0", "app.dll")), "dotnet build wrote no app/bin/Debug/net10.0/app.dll.");
Expect(File.Exists(Path.Combine(ideOut, "lib", "bin", "Debug", "net10.0", "lib.dll")), "dotnet build wrote no lib/bin/Debug/net10.0/lib.dll.");
// Restore and build add nothing to the source tree, so glob(["**/*.cs"]) in the package still matches only
// the sources of the targets, and no generated AssemblyInfo or GlobalUsings file duplicates their attributes.
var added = Directory.EnumerateFiles(workspace, "*", SearchOption.AllDirectories).Select(Path.GetFullPath).Where(f => !sourceTree.Contains(f) && !copiedSources.Contains(f)).ToList();
Expect(added.Count == 0, $"dotnet restore and build wrote into the source tree:\n{string.Join("\n", added)}");
var globbed = Directory.EnumerateFiles(package, "*.cs", SearchOption.AllDirectories).Select(Path.GetFullPath).Order(StringComparer.Ordinal).ToList();
Expect(globbed.SequenceEqual(copiedSources.Where(f => f.StartsWith(Path.GetFullPath(package), StringComparison.Ordinal)).Order(StringComparer.Ordinal)), $"glob([\"**/*.cs\"]) in the package matches\n{string.Join("\n", globbed)}");
// The IDE build runs with the runtime config options of the Bazel build.
var appConfig = File.ReadAllText(Path.Combine(ideOut, "app", "bin", "Debug", "net10.0", "app.runtimeconfig.json"));
Expect(appConfig.Contains("\"System.Globalization.Invariant\": true", StringComparison.Ordinal), $"The IDE build of app is not invariant:\n{appConfig}");
Expect(appConfig.Contains("\"System.Runtime.Serialization.EnableUnsafeBinaryFormatterSerialization\": true", StringComparison.Ordinal), $"The SDK default overrides an option of app in the IDE build:\n{appConfig}");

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
Has(razor, "<Content Include=\"Hello.razor\" Link=\"Hello.razor\" />");
Has(razor, "<Content Include=\"_Imports.razor\" Link=\"_Imports.razor\" />");
Expect(!razor.Contains("<Compile Include=\"Hello.razor\"", StringComparison.Ordinal), "razor_lib compiles Hello.razor as C#.");
var razorProps = File.ReadAllText(Path.Combine(razorPackage, "obj", "razor_lib", "bazel.props"));
Expect(!razorProps.Contains("_razor/", StringComparison.Ordinal), $"razor_lib leaked internal _razor/ links into bazel.props:\n{razorProps}");
using (var json = JsonDocument.Parse(File.ReadAllText(descriptions)))
{
    var sources = json.RootElement.GetProperty("sources").EnumerateArray().Select(e => e.GetString()!)
        .Concat(json.RootElement.GetProperty("razor_sources").EnumerateArray().Select(e => e.GetProperty("path").GetString()!));
    foreach (var path in sources)
    {
        File.Copy(Runfiles.Find(path, key => key == "_main/" + path), Path.Combine(workspace, path), overwrite: true);
    }
    StageBuilt(json.RootElement);
}
// The Web SDK also restores the Microsoft.AspNetCore.App.Internal.Assets package for a project with components, which
// holds only the framework scripts that a browser loads, and this restore has no NuGet source.
Expect(Dotnet("restore", razorProject, "-p:RequiresAspNetWebAssets=false").ExitCode == 0, "dotnet restore of razor_lib exited nonzero.");
var razorBuild = Dotnet("build", razorProject, "--no-restore", "-p:RequiresAspNetWebAssets=false", "-tl:off", "-nodeReuse:false", "-p:UseSharedCompilation=false");
Expect(razorBuild.ExitCode == 0, "dotnet build of razor_lib exited nonzero.");
Expect(!Regex.IsMatch(razorBuild.Output, @"\b(error|warning) [A-Z]+[0-9]+\b"), "dotnet build of razor_lib reported diagnostics.");
Expect(File.Exists(Path.Combine(outputBase, "csharp_ide", "tests", "integration", "razor_lib", "bin", "Debug", "net10.0", "RazorLib.dll")), "dotnet build wrote no RazorLib.dll under the output base.");

// The generators that trimmed apps turn on run in the IDE project too, independently of each other.
workspace = Path.Combine(tmp, "generators_ws");
outputBase = Path.Combine(tmp, "generators_output_base");
package = Path.Combine(workspace, "tests", "integration");
Directory.CreateDirectory(package);
File.WriteAllText(Path.Combine(workspace, "NuGet.Config"), "<configuration>\n  <packageSources>\n    <clear />\n  </packageSources>\n</configuration>\n");
File.Copy(Runfiles.Find("IdeGenerators.cs", key => key == "_main/tests/integration/IdeGenerators.cs"), Path.Combine(package, "IdeGenerators.cs"));
var generatorCases = new[]
{
    (Name: "ide_request_generator", Request: true, Binding: false),
    (Name: "ide_binding_generator", Request: false, Binding: true),
    (Name: "ide_no_generator", Request: false, Binding: false),
};
foreach (var c in generatorCases)
{
    descriptions = Description(c.Name + ".csharp_ide.json");
    Expect(Sync("//tests/integration:" + c.Name) == 0, $"sync of {c.Name} exited nonzero.");
    using (var json = JsonDocument.Parse(File.ReadAllText(descriptions)))
        StageBuilt(json.RootElement);
    var generatorProject = Path.Combine(package, c.Name + ".bazel.csproj");
    Expect(File.ReadAllText(generatorProject).Contains("<EnforceCodeStyleInBuild>true</EnforceCodeStyleInBuild>", StringComparison.Ordinal) == (c.Name == "ide_no_generator"),
        $"{c.Name}: the IDE project does not carry enforce_code_style_in_build.");
    Expect(Dotnet("restore", generatorProject).ExitCode == 0, $"dotnet restore of {c.Name} exited nonzero.");
    var emitted = Path.Combine(tmp, "emitted", c.Name);
    var generatorBuild = Dotnet("build", generatorProject, "--no-restore", "-tl:off", "-nodeReuse:false", "-p:UseSharedCompilation=false",
        "-p:EmitCompilerGeneratedFiles=true", "-p:CompilerGeneratedFilesOutputPath=" + emitted);
    Expect(generatorBuild.ExitCode == 0, $"dotnet build of {c.Name} exited nonzero.");
    var emittedFiles = Directory.Exists(emitted) ? Directory.GetFiles(emitted, "*.cs", SearchOption.AllDirectories) : Array.Empty<string>();
    bool HasGenerator(string generator) => emittedFiles.Any(file => Path.GetRelativePath(emitted, file).Split(Path.DirectorySeparatorChar)[0] == generator);
    Expect(HasGenerator("Microsoft.AspNetCore.Http.RequestDelegateGenerator") == c.Request,
        $"{c.Name}: expected the request delegate generator to run in dotnet build: {c.Request}. Generated:\n{string.Join("\n", emittedFiles)}");
    Expect(HasGenerator("Microsoft.Extensions.Configuration.Binder.SourceGeneration") == c.Binding,
        $"{c.Name}: expected the configuration binding generator to run in dotnet build: {c.Binding}. Generated:\n{string.Join("\n", emittedFiles)}");
}

// Two targets named lib in two packages build from one solution, and so does a target compiled from a directory of
// generated sources.
workspace = Path.Combine(tmp, "same_name_ws");
outputBase = Path.Combine(tmp, "same_name_output_base");
package = Path.Combine(workspace, "tests", "integration");
Directory.CreateDirectory(Path.Combine(package, "generated"));
File.WriteAllText(Path.Combine(workspace, "NuGet.Config"), "<configuration>\n  <packageSources>\n    <clear />\n  </packageSources>\n</configuration>\n");
descriptions = Description("generated/lib.csharp_ide.json") + Path.PathSeparator + Description("lib.csharp_ide.json");
Expect(Sync("//tests/integration:lib", "//tests/integration/generated:lib") == 0, "sync of two targets named lib exited nonzero.");
solutionFile = Path.Combine(workspace, "bazel.slnx");
var solution = File.ReadAllText(solutionFile);
Console.WriteLine(solution);
Has(solution, "<Project Path=\"tests/integration/lib.bazel.csproj\" />");
Has(solution, "<Project Path=\"tests/integration/generated/lib.bazel.csproj\" />");
foreach (var path in new[] { "tests/integration/Lib.cs", "tests/integration/LibInfo.cs" })
    File.Copy(Runfiles.Find(path, key => key == "_main/" + path), Path.Combine(workspace, path), overwrite: true);
foreach (var name in new[] { "lib.csharp_ide.json", "generated/lib.csharp_ide.json" })
{
    using var json = JsonDocument.Parse(File.ReadAllText(Description(name)));
    StageBuilt(json.RootElement);
}
using (var json = JsonDocument.Parse(File.ReadAllText(Description("generated/lib.csharp_ide.json"))))
{
    var generated = json.RootElement.GetProperty("generated_sources").EnumerateArray().Select(e => e.GetString()!).Single(p => p.EndsWith("/**/*.cs", StringComparison.Ordinal));
    Expect(generated.EndsWith("/lib_srcs/**/*.cs", StringComparison.Ordinal), $"The generated directory is described as {generated}.");
    var directory = generated[..^"/**/*.cs".Length];
    var staged = Path.Combine(outputBase, "execroot", "_main", directory, "Generated.cs");
    Directory.CreateDirectory(Path.GetDirectoryName(staged)!);
    // A runfiles manifest lists the generated directory as one entry, while a runfiles tree has its files.
    var shortDirectory = "_main/" + string.Join('/', directory.Split('/')[3..]);
    var found = Runfiles.Find(shortDirectory, key => key == shortDirectory || key == shortDirectory + "/Generated.cs");
    File.Copy(Directory.Exists(found) ? Path.Combine(found, "Generated.cs") : found, staged, overwrite: true);
}
Expect(Dotnet("restore", solutionFile).ExitCode == 0, "dotnet restore of two targets named lib exited nonzero.");
var sameNameBuild = Dotnet("build", solutionFile, "--no-restore", "-tl:off", "-nodeReuse:false", "-p:UseSharedCompilation=false");
Expect(sameNameBuild.ExitCode == 0, "dotnet build of two targets named lib exited nonzero.");
Expect(!Regex.IsMatch(sameNameBuild.Output, @"\b(error|warning) [A-Z]+[0-9]+\b"), "dotnet build of two targets named lib reported diagnostics.");
ideOut = Path.Combine(outputBase, "csharp_ide", "tests", "integration");
Expect(File.Exists(Path.Combine(ideOut, "lib", "bin", "Debug", "net10.0", "lib.dll")), "dotnet build wrote no lib.dll for //tests/integration:lib.");
Expect(File.Exists(Path.Combine(ideOut, "generated", "lib", "bin", "Debug", "net10.0", "lib.dll")), "dotnet build wrote no lib.dll for //tests/integration/generated:lib.");

// A friend builds against the internals of the library project, which it references by the reference assembly that
// project reports, so the IDE maps it to that project. The app reads its resources under the names Bazel gives them.
workspace = Path.Combine(tmp, "friend_ws");
outputBase = Path.Combine(tmp, "friend_output_base");
package = Path.Combine(workspace, "tests", "integration");
Directory.CreateDirectory(package);
File.WriteAllText(Path.Combine(workspace, "NuGet.Config"), "<configuration>\n  <packageSources>\n    <clear />\n  </packageSources>\n</configuration>\n");
descriptions = Description("ide_friend.csharp_ide.json") + Path.PathSeparator + Description("ide_secret.csharp_ide.json");
Expect(Sync("//tests/integration:ide_friend") == 0, "sync of ide_friend exited nonzero.");
string secretRef = "";
foreach (var name in new[] { "ide_secret", "ide_friend" })
{
    using var json = JsonDocument.Parse(File.ReadAllText(Description(name + ".csharp_ide.json")));
    var references = json.RootElement.GetProperty("references").EnumerateArray().Select(e => e.GetString()!).ToList();
    Expect(!references.Any(p => Path.GetFileName(p).StartsWith(name + ".", StringComparison.Ordinal)), $"{name} references itself:\n{string.Join("\n", references)}");
    if (name == "ide_secret")
        secretRef = json.RootElement.GetProperty("ref_assembly").GetString()!;
    else
        Expect(references.Contains(secretRef), $"ide_friend does not reference {secretRef}, the reference assembly of ide_secret:\n{string.Join("\n", references)}");
    var sources = json.RootElement.GetProperty("sources").EnumerateArray().Select(e => e.GetString()!)
        .Concat(json.RootElement.GetProperty("resources").EnumerateArray().Select(e => e.GetProperty("path").GetString()!))
        .Concat(json.RootElement.GetProperty("additional_files").EnumerateArray().Select(e => e.GetString()!))
        .Concat(json.RootElement.GetProperty("editorconfig_files").EnumerateArray().Select(e => e.GetString()!))
        .Where(p => !p.StartsWith("bazel-out/", StringComparison.Ordinal));
    foreach (var path in sources)
    {
        var dest = Path.Combine(workspace, path);
        Directory.CreateDirectory(Path.GetDirectoryName(dest)!);
        File.Copy(Runfiles.Find(path, key => key == "_main/" + path), dest, overwrite: true);
    }
    StageBuilt(json.RootElement);
}
var friend = File.ReadAllText(Path.Combine(package, "ide_friend.bazel.csproj"));
Console.WriteLine(friend);
Has(friend, "<Version>2.3.4-beta.1</Version>");
Has(friend, "<EmbeddedResource Include=\"IdeStrings.resx\" LogicalName=\"ide_friend.IdeStrings.resources\" />");
Has(friend, "<EmbeddedResource Include=\"IdeStrings.fr.resx\" LogicalName=\"ide_friend.IdeStrings.fr.resources\" />");
Has(friend, "<EmbeddedResource Include=\"IdeData.txt\" LogicalName=\"ide_friend.%24%28Data%29%40%27x%27%3B%281%29.txt\" />");
Has(friend, "<AdditionalFiles Include=\"additional_files/greeting.txt\" />");
Has(friend, "<EditorConfigFiles Include=\"Ide.editorconfig\" />");
var friendProps = File.ReadAllText(Path.Combine(package, "obj", "ide_friend", "bazel.props"));
Has(friendProps, "<AdditionalFiles Include=\"$(BazelExecRoot)bazel-out/");
Has(friendProps, "gen_extra.txt\" />");
Has(friendProps, "<EditorConfigFiles Include=\"$(BazelExecRoot)bazel-out/");
Has(friendProps, "gen.editorconfig\" />");
solutionFile = Path.Combine(workspace, "bazel.slnx");
Expect(Dotnet("restore", solutionFile).ExitCode == 0, "dotnet restore of ide_friend exited nonzero.");
var friendBuild = Dotnet("build", solutionFile, "--no-restore", "-tl:off", "-nodeReuse:false", "-p:UseSharedCompilation=false");
Expect(friendBuild.ExitCode == 0, "dotnet build of ide_friend exited nonzero.");
Expect(!Regex.IsMatch(friendBuild.Output, @"\b(error|warning) [A-Z]+[0-9]+\b"), "dotnet build of ide_friend reported diagnostics.");
// The projects reference Bazel's reference assemblies, which the deps.json names, so the library the IDE built goes
// next to the app in their place.
var friendBin = Path.Combine(outputBase, "csharp_ide", "tests", "integration", "ide_friend", "bin", "Debug", "net10.0");
File.Delete(Path.Combine(friendBin, "ide_friend.deps.json"));
File.Copy(Path.Combine(outputBase, "csharp_ide", "tests", "integration", "ide_secret", "bin", "Debug", "net10.0", "ide_secret.dll"), Path.Combine(friendBin, "ide_secret.dll"), overwrite: true);
var friendRun = Dotnet(Path.Combine(friendBin, "ide_friend.dll"));
Expect(friendRun.ExitCode == 0 && friendRun.Output.Trim() == "friend Hello Bonjour data hello from an additional file", $"The IDE build of ide_friend printed {friendRun.Output}");

// Rerunning IDE sync on a synced workspace leaves every file it wrote, and its mtime, as it was.
var synced = Directory.EnumerateFiles(workspace, "*", SearchOption.AllDirectories)
    .Where(f => f.EndsWith(".bazel.csproj", StringComparison.Ordinal) || f.EndsWith("bazel.props", StringComparison.Ordinal) || f.EndsWith(".slnx", StringComparison.Ordinal)).ToList();
Expect(synced.Count >= 4, $"sync wrote only {synced.Count} files in {workspace}.");
var old = new DateTime(2020, 1, 1, 0, 0, 0, DateTimeKind.Utc);
foreach (var file in synced)
    File.SetLastWriteTimeUtc(file, old);
Expect(Sync("//tests/integration:ide_friend") == 0, "rerunning sync of ide_friend exited nonzero.");
foreach (var file in synced)
    Expect(File.GetLastWriteTimeUtc(file) == old, $"rerunning IDE sync rewrote {Path.GetRelativePath(workspace, file)}.");

Console.WriteLine("Projects generated from the build graph verified.");
return 0;
