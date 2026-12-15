using System;
using System.Diagnostics;
using System.IO;
using System.Linq;
using RulesCsharp.Tests;

var suffix = OperatingSystem.IsWindows() ? "csharp/dotnet.bat" : "csharp/dotnet";
var dotnet = Runfiles.Find("//csharp:dotnet", key => key.EndsWith(suffix, StringComparison.Ordinal));
var sdkVersion = Runfiles.All.Keys
    .Select(key => key.Split('/'))
    .Where(parts => parts.Length == 4 && parts[1] == "sdk" && parts[3] == "dotnet.dll")
    .Select(parts => parts[2])
    .Distinct()
    .Single();

var workDir = Path.Combine(Environment.GetEnvironmentVariable("TEST_TMPDIR") ?? Path.GetTempPath(), "dotnet_cli");
Directory.CreateDirectory(workDir);

(int ExitCode, string Output) Run(string arguments, string? launcher = null, params (string Name, string Value)[] env)
{
    var psi = new ProcessStartInfo(launcher ?? dotnet, arguments) { UseShellExecute = false, RedirectStandardOutput = true };
    foreach (var (name, value) in env)
    {
        psi.Environment[name] = value;
    }
    psi.Environment["BUILD_WORKING_DIRECTORY"] = workDir;
    psi.Environment["DOTNET_CLI_HOME"] = workDir;
    psi.Environment["NUGET_PACKAGES"] = Path.Combine(workDir, "packages");
    if (OperatingSystem.IsWindows())
    {
        // NuGet on Windows builds its config and cache paths from these, and bazel test doesn't pass them.
        // bazel run keeps the caller's environment.
        foreach (var name in new[] { "APPDATA", "LOCALAPPDATA", "PROGRAMDATA", "PROGRAMFILES(X86)" })
        {
            psi.Environment[name] = Path.Combine(workDir, name);
        }
    }
    using var process = Process.Start(psi)!;
    var output = process.StandardOutput.ReadToEnd().Trim();
    process.WaitForExit();
    return (process.ExitCode, output);
}

var version = Run("--version");
if (version.ExitCode != 0 || version.Output != sdkVersion)
{
    Console.Error.WriteLine($"dotnet --version exited {version.ExitCode} with '{version.Output}', expected the toolchain SDK {sdkVersion}.");
    return 1;
}
Console.WriteLine($"dotnet --version printed {version.Output}");

// Started from another tool's runfiles, the inherited manifest and runfiles dir don't have the muxer,
// so a launcher with no runfiles tree next to it finds it in its own manifest.
// Bazel 7 also lists external repos under _main/external/, so match the repo's own entry.
var muxerKey = Runfiles.All.Keys.Single(key => key.EndsWith($"/sdk/{sdkVersion}/dotnet.dll", StringComparison.Ordinal) && !key.StartsWith("_main/external/", StringComparison.Ordinal))
    .Split('/')[0] + (OperatingSystem.IsWindows() ? "/dotnet.exe" : "/dotnet");
var copyDir = Path.Combine(workDir, "copy");
var emptyDir = Path.Combine(workDir, "empty");
Directory.CreateDirectory(copyDir);
Directory.CreateDirectory(emptyDir);
var copy = Path.Combine(copyDir, Path.GetFileName(dotnet));
File.Copy(dotnet, copy);
File.WriteAllText(copy + ".runfiles_manifest", $"{muxerKey} {Runfiles.All[muxerKey]}\n");
var otherManifest = Path.Combine(workDir, "other.runfiles_manifest");
File.WriteAllText(otherManifest, "_main/other/tool " + otherManifest + "\n");
var fallback = Run("--version", copy, ("RUNFILES_MANIFEST_FILE", otherManifest), ("RUNFILES_DIR", emptyDir));
if (fallback.ExitCode != 0 || fallback.Output != sdkVersion)
{
    Console.Error.WriteLine($"dotnet --version with a foreign RUNFILES_MANIFEST_FILE exited {fallback.ExitCode} with '{fallback.Output}', expected the toolchain SDK {sdkVersion}.");
    return 1;
}
Console.WriteLine($"dotnet --version with a foreign RUNFILES_MANIFEST_FILE printed {fallback.Output}");

// The README command: restore in the caller's directory writes packages.lock.json there.
// No package sources, so it stays offline.
var tfm = "net" + sdkVersion.Split('.')[0] + ".0";
File.WriteAllText(Path.Combine(workDir, "App.csproj"), $"""
    <Project Sdk="Microsoft.NET.Sdk">
      <PropertyGroup>
        <TargetFramework>{tfm}</TargetFramework>
      </PropertyGroup>
    </Project>
    """);
File.WriteAllText(Path.Combine(workDir, "NuGet.Config"), "<configuration>\n  <packageSources>\n    <clear />\n  </packageSources>\n</configuration>\n");

var restore = Run("restore --use-lock-file");
var lockFile = Path.Combine(workDir, "packages.lock.json");
if (restore.ExitCode != 0 || !File.Exists(lockFile) || !File.ReadAllText(lockFile).Contains($"\"{tfm}\""))
{
    Console.Error.WriteLine($"dotnet restore --use-lock-file exited {restore.ExitCode} and did not write a {tfm} lock in {workDir}:\n{restore.Output}");
    return 1;
}
Console.WriteLine($"dotnet restore wrote {lockFile}");
return 0;
