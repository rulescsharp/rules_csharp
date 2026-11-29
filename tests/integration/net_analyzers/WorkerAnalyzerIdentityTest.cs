using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Text;
using RulesCsharp.Tests;

// Two generators, each next to its own Shared 1.0.0.0, compiled one after the other in one worker. The second
// compile used to run its generator against the first Shared.
var lines = File.ReadAllLines(Runfiles.Find("worker_files.txt", k => k.EndsWith("tests/integration/net_analyzers/worker_files.txt", StringComparison.Ordinal)))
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

var outputs = new List<string>();
foreach (var tag in new[] { "one", "two" })
{
    var dir = Directory.CreateDirectory(Path.Combine(root, tag)).FullName;
    var shared = Path.Combine(dir, "Shared.dll");
    Compile(dir, "Shared", $$"""
        [assembly: System.Reflection.AssemblyVersion("1.0.0.0")]
        namespace Shared { public static class Tag { public static string Get() => "{{tag}}"; } }
        """);
    // The generator sits apart from Shared, as a package's dotnet/cs analyzers do, so the loader resolves Shared by
    // identity among the request's analyzers and not from the generator's own directory.
    var genDir = Directory.CreateDirectory(Path.Combine(dir, "cs")).FullName;
    Compile(genDir, "Gen", """
        using Microsoft.CodeAnalysis;
        [Generator]
        public sealed class TagGenerator : IIncrementalGenerator
        {
            public void Initialize(IncrementalGeneratorInitializationContext context) =>
                context.RegisterPostInitializationOutput(c => c.AddSource("Tag.g.cs", "#warning generated-" + Shared.Tag.Get() + "\n"));
        }
        """, "-r:" + roslyn, "-r:" + shared);
    outputs.Add(Compile(dir, "Uses", "class Uses { }", "-analyzer:" + Path.Combine(genDir, "Gen.dll"), "-analyzer:" + shared));
}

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
