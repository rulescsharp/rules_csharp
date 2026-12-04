using System;
using System.Diagnostics;
using RulesCsharp.Runfiles;

var runfiles = Runfiles.Create();
var child = runfiles.Rlocation("_main/runfiles_env/child" + (OperatingSystem.IsWindows() ? ".exe" : ""));
if (child == null)
{
    Console.WriteLine("FAILED: the child binary is not in the runfiles");
    return 1;
}

// Drop the runfiles variables Bazel set, so the child sees only what EnvVars hands it.
var psi = new ProcessStartInfo(child) { UseShellExecute = false, RedirectStandardOutput = true };
foreach (var key in new[] { "RUNFILES_MANIFEST_FILE", "RUNFILES_DIR", "JAVA_RUNFILES", "TEST_SRCDIR" })
{
    psi.Environment.Remove(key);
}
foreach (var (key, value) in runfiles.EnvVars())
{
    psi.Environment[key] = value;
}

using var process = Process.Start(psi)!;
var output = process.StandardOutput.ReadToEnd();
process.WaitForExit();
if (process.ExitCode != 0 || output != "runfiles ok")
{
    Console.WriteLine($"FAILED: child exited {process.ExitCode} and printed '{output}'");
    return 1;
}
Console.WriteLine($"child read: {output}");
return 0;
