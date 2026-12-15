using System;
using System.Diagnostics;
using System.IO;
using RulesCsharp.Runfiles;

var runfiles = Runfiles.Create();
var env = runfiles.EnvVars();
if (env.Count == 0)
{
    Console.WriteLine("FAILED: EnvVars returned nothing");
    return 1;
}
foreach (var (key, value) in env)
{
    if (!Path.IsPathRooted(value))
    {
        Console.WriteLine($"FAILED: {key} is not absolute: {value}");
        return 1;
    }
}

var childPath = Environment.GetEnvironmentVariable("CHILD") ?? "";
if (childPath != Environment.GetEnvironmentVariable("CHILD_FROM_ABSOLUTE_LABEL"))
{
    Console.WriteLine($"FAILED: CHILD_FROM_ABSOLUTE_LABEL differs from CHILD {childPath}");
    return 1;
}
var child = runfiles.Rlocation(childPath);
if (child == null)
{
    Console.WriteLine("FAILED: Rlocation returned nothing for the child binary");
    return 1;
}

// The test inherits runfiles variables from Bazel. Drop them so the child sees only what
// EnvVars hands it, as a binary started outside of bazel test would.
var psi = new ProcessStartInfo(child) { UseShellExecute = false, RedirectStandardOutput = true };
foreach (var key in new[] { "RUNFILES_MANIFEST_FILE", "RUNFILES_DIR", "JAVA_RUNFILES", "TEST_SRCDIR" })
{
    psi.Environment.Remove(key);
}
foreach (var (key, value) in env)
{
    psi.Environment[key] = value;
}

using var process = Process.Start(psi)!;
var output = process.StandardOutput.ReadToEnd();
process.WaitForExit();
if (process.ExitCode != 0 || output != "runfiles-ok")
{
    Console.WriteLine($"FAILED: child exited {process.ExitCode} and printed {output}");
    return 1;
}
Console.WriteLine("child found its runfiles");
return 0;
