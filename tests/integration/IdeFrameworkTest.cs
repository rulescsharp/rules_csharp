using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Text.Json;
using System.Text.RegularExpressions;
using RulesCsharp.Tests;

string Exe(string name) => name + (OperatingSystem.IsWindows() ? ".exe" : "");
var sync = Runfiles.Find("//csharp:sync", key => key.EndsWith("csharp/" + Exe("sync"), StringComparison.Ordinal));
var fakeBazel = Runfiles.Find(":fake_bazel", key => key.EndsWith("tests/integration/" + Exe("fake_bazel"), StringComparison.Ordinal));

void Expect(bool condition, string failure)
{
    if (!condition)
    {
        throw new Exception("FAILED: " + failure);
    }
}

// Each description is under net10_app_ide_descriptions/<index>/tests/integration.
var descriptions = Runfiles.All
    .Where(e => Regex.IsMatch(e.Key, @"tests/integration/net10_app_ide_descriptions/[0-9]+/tests/integration/[^/]+\.csharp_ide\.json$"))
    .Select(e => e.Value)
    .Distinct()
    .ToList();
string Framework(string path)
{
    using var json = JsonDocument.Parse(File.ReadAllText(path));
    return json.RootElement.GetProperty("target_framework").GetString()!;
}
var libFrameworks = descriptions.Where(d => Path.GetFileName(d) == "lib.csharp_ide.json").Select(Framework).OrderBy(f => f).ToList();
Expect(libFrameworks.SequenceEqual(new[] { "net10.0", "net11.0" }), $"Expected :lib described for net10.0 and net11.0, got {string.Join(", ", libFrameworks)}.");

var tmp = Environment.GetEnvironmentVariable("TEST_TMPDIR") ?? Path.GetTempPath();
var workspace = Path.Combine(tmp, "ws");
var package = Path.Combine(workspace, "tests", "integration");
Directory.CreateDirectory(package);

// Either order of the descriptions gives the same projects.
var results = new List<string>();
foreach (var order in new[] { descriptions.OrderBy(d => d, StringComparer.Ordinal), descriptions.OrderByDescending(d => d, StringComparer.Ordinal) })
{
    var psi = new ProcessStartInfo(sync) { UseShellExecute = false };
    psi.ArgumentList.Add("--workspace=" + workspace);
    psi.ArgumentList.Add("--output_base=" + Path.Combine(tmp, "output_base"));
    psi.ArgumentList.Add("--bazel=" + fakeBazel);
    psi.Environment["FAKE_BAZEL_ARGS"] = Path.Combine(tmp, "bazel_args.txt");
    psi.Environment["FAKE_BAZEL_DESCRIPTIONS"] = string.Join(Path.PathSeparator, order);
    using (var process = Process.Start(psi)!)
    {
        process.WaitForExit();
        Expect(process.ExitCode == 0, "sync exited nonzero.");
    }

    var app = File.ReadAllText(Path.Combine(package, "net10_app.bazel.csproj"));
    var lib = File.ReadAllText(Path.Combine(package, "lib.bazel.csproj"));
    var appBuilt = File.ReadAllText(Path.Combine(package, "obj", "net10_app", "bazel.props"));
    var libBuilt = File.ReadAllText(Path.Combine(package, "obj", "lib", "bazel.props"));
    Console.WriteLine(lib);
    Expect(app.Contains("<TargetFramework>net10.0</TargetFramework>", StringComparison.Ordinal), $"net10_app.bazel.csproj does not target net10.0:\n{app}");
    // The IDE maps a reference back to a project when its path is the TargetRefPath of that project.
    var hint = Regex.Match(appBuilt, "<Reference Include=\"lib\" HintPath=\"([^\"]+)\" />");
    Expect(hint.Success, $"net10_app.bazel.csproj does not reference lib:\n{app}");
    var targetRefPath = Regex.Match(libBuilt, "<TargetRefPath>([^<]+)</TargetRefPath>");
    Expect(targetRefPath.Success && targetRefPath.Groups[1].Value == hint.Groups[1].Value, $"lib.bazel.csproj has a TargetRefPath other than {hint.Groups[1].Value}:\n{lib}");
    // A net10.0 project can't reference a net11.0 one.
    Expect(lib.Contains("<TargetFramework>net10.0</TargetFramework>", StringComparison.Ordinal), $"lib.bazel.csproj does not target net10.0:\n{lib}");
    results.Add(lib + libBuilt);
}

Expect(results.Count == 2 && results[0] == results[1], "The two orders of the descriptions gave different lib projects.");
Console.WriteLine("A library described for two frameworks gets the project of the lower one.");
