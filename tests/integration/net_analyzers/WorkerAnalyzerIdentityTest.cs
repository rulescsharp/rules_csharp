using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Text;
using RulesCsharp.Tests;

// Two generators, each next to its own Shared 1.0.0.0, compiled one after the other in one worker. The second
// compile used to run its generator against the first Shared. Then a third generator whose Shared isn't passed at all
// must fail to load as it does with a fresh csc, and not pick up a Shared an earlier compile brought. Last, the first
// generator is rebuilt in place twice, and each later compile must run the newest build in the worker itself, with
// no worker restart and no fresh csc. The generator reports the process it runs in to tell the two apart.
var lines = File.ReadAllLines(Runfiles.Find("worker_files_newest.txt", k => k.EndsWith("tests/integration/net_analyzers/worker_files_newest.txt", StringComparison.Ordinal)))
    .Select(l => l.Split(' ', 2))
    .ToList();
string Rlocation(string path) => Runfiles.All[path];
var worker = Rlocation(lines.Single(l => l[0] == "worker")[1]);
var roslyn = Rlocation(lines.First(l => l[0] == "roslyn")[1]);
var refs = lines.Where(l => l[0] == "ref").Select(l => "-r:" + Rlocation(l[1])).ToList();
var root = Directory.CreateTempSubdirectory().FullName;

var dotnet = Rlocation(lines.Single(l => l[0] == "dotnet")[1]);
var start = new ProcessStartInfo(dotnet)
{
    ArgumentList = { "exec", worker, "--roslyn-dir=" + Path.GetDirectoryName(roslyn), "--persistent_worker" },
    RedirectStandardInput = true,
    RedirectStandardOutput = true,
    UseShellExecute = false,
};
start.Environment["DOTNET_ROOT"] = Path.GetDirectoryName(dotnet);
using var process = Process.Start(start)!;
var pid = " pid " + process.Id;
var stdin = process.StandardInput.BaseStream;
var stdout = process.StandardOutput.BaseStream;
var requestId = 0;

string Compile(string dir, string name, string code, params string[] args)
{
    var source = Path.Combine(dir, name + ".cs");
    File.WriteAllText(source, code);
    var compileArgs = new List<string> { "-target:library", "-nologo", "-nostdlib", "-out:" + Path.Combine(dir, name + ".dll"), source };
    compileArgs.AddRange(refs);
    compileArgs.AddRange(args);

    // WorkRequest: repeated string arguments = 1, int32 request_id = 3.
    var body = new MemoryStream();
    foreach (var arg in compileArgs)
    {
        var bytes = Encoding.UTF8.GetBytes(arg);
        body.WriteByte(0x0a);
        WriteVarint(body, (ulong)bytes.Length);
        body.Write(bytes);
    }
    body.WriteByte(0x18);
    WriteVarint(body, (ulong)++requestId);
    WriteVarint(stdin, (ulong)body.Length);
    body.WriteTo(stdin);
    stdin.Flush();

    // WorkResponse: int32 exit_code = 1, string output = 2, int32 request_id = 3.
    var response = new byte[ReadVarint(stdout)];
    stdout.ReadExactly(response);
    return Encoding.UTF8.GetString(response);
}

// Builds Shared and a generator that uses it, and returns the generator's path.
string Generator(string tag, string name, string prefix = "generated-")
{
    var dir = Directory.CreateDirectory(Path.Combine(root, tag)).FullName;
    Compile(dir, "Shared", $$"""
        [assembly: System.Reflection.AssemblyVersion("1.0.0.0")]
        namespace Shared { public static class Tag { public static string Get() => "{{tag}}"; } }
        """);
    // The generator sits apart from Shared, as a package's dotnet/cs analyzers do, so the loader resolves Shared by
    // identity among the request's analyzers and not from the generator's own directory.
    var genDir = Directory.CreateDirectory(Path.Combine(dir, "cs")).FullName;
    var output = Compile(genDir, name, $$"""
        using Microsoft.CodeAnalysis;
        [Generator]
        public sealed class TagGenerator : IIncrementalGenerator
        {
            public void Initialize(IncrementalGeneratorInitializationContext context) =>
                context.RegisterPostInitializationOutput(c => c.AddSource("Tag.g.cs", "#warning {{prefix}}" + Shared.Tag.Get() + " pid " + System.Environment.ProcessId + "\n"));
        }
        """, "-r:" + roslyn, "-r:" + Path.Combine(dir, "Shared.dll"));
    if (output.Contains("error CS", StringComparison.Ordinal))
    {
        throw new InvalidOperationException($"Building generator {tag}/{name} failed: {output}");
    }
    return Path.Combine(genDir, name + ".dll");
}

var outputs = new List<string>();
foreach (var tag in new[] { "one", "two" })
{
    var dir = Path.Combine(root, tag);
    outputs.Add(Compile(dir, "Uses", "class Uses { }", "-analyzer:" + Generator(tag, "Gen"), "-analyzer:" + Path.Combine(dir, "Shared.dll")));
}
var lone = Compile(Path.Combine(root, "lone"), "Uses", "class Uses { }", "-analyzer:" + Generator("lone", "LoneGen"));
var oneDir = Path.Combine(root, "one");
var oneAnalyzers = new[] { Path.Combine(oneDir, "cs", "Gen.dll"), Path.Combine(oneDir, "Shared.dll") };
string[] Rebuild(string prefix)
{
    // Bazel replaces an action's old outputs before it runs again, so the rebuilt files are new files at the same
    // paths. Windows won't delete an image the worker has loaded but will rename it.
    foreach (var loaded in oneAnalyzers)
    {
        File.Move(loaded, loaded + "." + prefix);
    }
    Generator("one", "Gen", prefix);
    return oneAnalyzers.Select(a => "-analyzer:" + a).ToArray();
}
// A quoted define list in an option must reach csc as it does from a param file.
var edited = Compile(oneDir, "Uses", "class Uses { }\n#if A && B\n#warning defined-a-b\n#endif\n", [.. Rebuild("edited-"), "-define:\"A;B\""]);
var again = Compile(oneDir, "Again", "class Again { }", [.. oneAnalyzers.Select(a => "-analyzer:" + a)]);
var twice = Compile(oneDir, "Twice", "class Twice { }", Rebuild("twice-"));

stdin.Close();
process.WaitForExit();
var failed = false;
foreach (var (tag, output) in new[] { "one", "two" }.Zip(outputs))
{
    if (!output.Contains("generated-" + tag))
    {
        Console.Error.WriteLine($"Expected generated-{tag} from the generator built against Shared {tag}, got: {output}");
        failed = true;
    }
}
if (!lone.Contains("CS8784") || lone.Contains("generated-"))
{
    Console.Error.WriteLine($"Expected the generator without its Shared to fail to load, as with a fresh csc, got: {lone}");
    failed = true;
}
foreach (var (output, expected) in new[] { (edited, "edited-one"), (again, "edited-one"), (twice, "twice-one") })
{
    if (!output.Contains(expected + pid + "'") || output.Contains("generated-one") || (expected == "twice-one" && output.Contains("edited-one")))
    {
        Console.Error.WriteLine($"Expected {expected} from the newest generator build, run in the worker ({pid.Trim()}), got: {output}");
        failed = true;
    }
}
if (!edited.Contains("defined-a-b"))
{
    Console.Error.WriteLine($"Expected -define:\"A;B\" to define A and B, got: {edited}");
    failed = true;
}
return failed ? 1 : 0;

static void WriteVarint(Stream stream, ulong value)
{
    while (value >= 0x80)
    {
        stream.WriteByte((byte)(value | 0x80));
        value >>= 7;
    }
    stream.WriteByte((byte)value);
}

static int ReadVarint(Stream stream)
{
    int value = 0;
    for (var shift = 0; ; shift += 7)
    {
        var b = stream.ReadByte();
        if (b < 0)
        {
            throw new EndOfStreamException("CscWorker closed its output.");
        }
        value |= (b & 0x7f) << shift;
        if (b < 0x80)
        {
            return value;
        }
    }
}
