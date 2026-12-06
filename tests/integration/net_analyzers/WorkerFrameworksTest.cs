using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Text;
using RulesCsharp.Tests;

// Every target framework compiles with the newest SDK's CscWorker, so one worker sees the System.Text.Json generator of
// the net8.0 and the net10.0 reference packs, which share a name at different versions and paths. Compiles that go
// net8.0, net10.0, net8.0 must each run the generator of their own pack.
Dictionary<string, List<string[]>> Manifest(string tfm) => File.ReadAllLines(Runfiles.Find($"worker_files_{tfm}.txt", k => k.EndsWith($"tests/integration/net_analyzers/worker_files_{tfm}.txt", StringComparison.Ordinal)))
    .Select(l => l.Split(' ', 2))
    .GroupBy(l => l[0])
    .ToDictionary(g => g.Key, g => g.ToList());
string Rlocation(string path) => Runfiles.All[path];
var manifests = new Dictionary<string, Dictionary<string, List<string[]>>> { ["8"] = Manifest("net80"), ["10"] = Manifest("net100") };
if (manifests["8"]["worker"][0][1] != manifests["10"]["worker"][0][1])
{
    Console.Error.WriteLine($"Expected one CscWorker for both frameworks, got {manifests["8"]["worker"][0][1]} and {manifests["10"]["worker"][0][1]}");
    return 1;
}
var worker = Rlocation(manifests["10"]["worker"][0][1]);
var roslyn = Rlocation(manifests["10"]["roslyn"][0][1]);
var dotnet = Rlocation(manifests["10"]["dotnet"][0][1]);
var root = Directory.CreateTempSubdirectory().FullName;
var source = Path.Combine(root, "Point.cs");
File.WriteAllText(source, """
    using System.Text.Json.Serialization;
    public sealed record Point(int X, int Y);
    [JsonSerializable(typeof(Point))]
    internal partial class PointContext : JsonSerializerContext { }
    """);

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
var failed = false;
var requestId = 0;
foreach (var version in new[] { "8", "10", "8" })
{
    var manifest = manifests[version];
    // csc writes generated files only under an output directory that exists.
    var generated = Directory.CreateDirectory(Path.Combine(root, $"{++requestId}-net{version}")).FullName;
    var compileArgs = new List<string> { "-target:library", "-nologo", "-nostdlib", "-out:" + generated + ".dll", "-generatedfilesout:" + generated, source };
    compileArgs.AddRange(manifest["ref"].Select(l => "-r:" + Rlocation(l[1])));
    compileArgs.AddRange(manifest["generator"].Select(l => "-analyzer:" + Rlocation(l[1])));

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
    WriteVarint(body, (ulong)requestId);
    WriteVarint(stdin, (ulong)body.Length);
    body.WriteTo(stdin);
    stdin.Flush();

    // WorkResponse: int32 exit_code = 1, string output = 2, int32 request_id = 3. CscWorker writes exit_code first.
    var response = new byte[ReadVarint(stdout)];
    stdout.ReadExactly(response);
    if (response[0] != 0x08 || response[1] != 0)
    {
        Console.Error.WriteLine($"net{version}.0 compile {requestId} failed: {Encoding.UTF8.GetString(response)}");
        failed = true;
        continue;
    }
    var code = string.Concat(Directory.EnumerateFiles(generated, "*.cs", SearchOption.AllDirectories).Select(File.ReadAllText));
    var expected = $"\"System.Text.Json.SourceGeneration\", \"{version}.";
    if (!code.Contains(expected))
    {
        Console.Error.WriteLine($"Expected net{version}.0 compile {requestId} to run the {version}.x System.Text.Json generator, got: {code[..Math.Min(code.Length, 600)]}");
        failed = true;
    }
}
stdin.Close();
process.WaitForExit();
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
