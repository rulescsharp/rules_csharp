using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Text;
using RulesCsharp.Tests;

// Each analyzer load used to stay in the worker for good, about 3 MB per compile.
const int Requests = 300;
const long MaxGrowthBytes = 200L << 20;

// A build has many libraries with different analyzer sets. Going around them again must not load them again.
// Garbage the GC hasn't collected yet moves the working set by up to about 85 MB either way, while reloading the
// sets adds about 200 MB on every pass. Bounding the growth per pass over several passes keeps the two apart.
const int Sets = 30;
const int Passes = 6;
const long MaxRotationGrowthBytes = (Passes - 1) * (40L << 20);

var lines = File.ReadAllLines(Runfiles.Find("worker_files.txt", k => k.EndsWith("tests/integration/net_analyzers/worker_files.txt", StringComparison.Ordinal)))
    .Select(l => l.Split(' ', 2))
    .ToList();
string Rlocation(string path) => Runfiles.All[path];
var worker = Rlocation(lines.Single(l => l[0] == "worker")[1]);
var roslynDir = Path.GetDirectoryName(Rlocation(lines.First(l => l[0] == "roslyn")[1]))!;
var source = Runfiles.Find("Rethrows.cs", k => k.EndsWith("tests/integration/net_analyzers/Rethrows.cs", StringComparison.Ordinal));
var outDir = Directory.CreateTempSubdirectory().FullName;

var analyzers = lines.Where(l => l[0] == "analyzer").Select(l => Rlocation(l[1])).ToList();
var refs = lines.Where(l => l[0] == "ref").Select(l => "-r:" + Rlocation(l[1])).ToList();
List<string> CompileArgs(IEnumerable<string> analyzerPaths) =>
    new List<string> { "-target:library", "-nologo", "-nostdlib", "-out:" + Path.Combine(outDir, "Rethrows.dll"), source }
        .Concat(analyzerPaths.Select(a => "-analyzer:" + a))
        .Concat(refs)
        .ToList();
var compileArgs = CompileArgs(analyzers);

// The same analyzers copied to their own directory are a different set to the worker, like another library's.
var setArgs = Enumerable.Range(0, Sets).Select(i =>
{
    var dir = Directory.CreateDirectory(Path.Combine(outDir, "set" + i)).FullName;
    return CompileArgs(analyzers.Select(a =>
    {
        var copy = Path.Combine(dir, Path.GetFileName(a));
        File.Copy(a, copy);
        return copy;
    }));
}).ToList();

// Run CscWorker.dll directly, so the process measured is the worker.
var dotnet = Rlocation(lines.Single(l => l[0] == "dotnet")[1]);
var start = new ProcessStartInfo(dotnet)
{
    ArgumentList = { "exec", worker, "--roslyn-dir=" + roslynDir, "--persistent_worker" },
    RedirectStandardInput = true,
    RedirectStandardOutput = true,
    UseShellExecute = false,
};
start.Environment["DOTNET_ROOT"] = Path.GetDirectoryName(dotnet);
using var process = Process.Start(start)!;
var stdin = process.StandardInput.BaseStream;
var stdout = process.StandardOutput.BaseStream;

string? Compile(List<string> args, int id)
{
    // WorkRequest: repeated string arguments = 1, int32 request_id = 3.
    var body = new MemoryStream();
    foreach (var arg in args)
    {
        var bytes = Encoding.UTF8.GetBytes(arg);
        body.WriteByte(0x0a);
        WriteVarint(body, (ulong)bytes.Length);
        body.Write(bytes);
    }
    body.WriteByte(0x18);
    WriteVarint(body, (ulong)id);
    WriteVarint(stdin, (ulong)body.Length);
    body.WriteTo(stdin);
    stdin.Flush();

    // WorkResponse: int32 exit_code = 1, string output = 2, int32 request_id = 3.
    var response = new byte[ReadVarint(stdout)];
    stdout.ReadExactly(response);
    var text = Encoding.UTF8.GetString(response);
    return text.Contains("CA2200") ? null : $"Request {id}: expected the SDK's CA2200 warning, got: {text}";
}

long firstBytes = 0;
for (var id = 1; id <= Requests; id++)
{
    if (Compile(compileArgs, id) is { } error)
    {
        Console.Error.WriteLine(error);
        return 1;
    }

    process.Refresh();
    if (id == 50)
    {
        firstBytes = process.WorkingSet64;
    }
    if (id == 50 || id == Requests)
    {
        Console.WriteLine($"Request {id}: worker working set {process.WorkingSet64 >> 20} MB");
    }
}

var growth = process.WorkingSet64 - firstBytes;
if (growth > MaxGrowthBytes)
{
    Console.Error.WriteLine($"Worker grew {growth >> 20} MB over {Requests - 50} compiles, more than {MaxGrowthBytes >> 20} MB.");
    return 1;
}

var rotationBytes = new long[Passes];
for (var pass = 0; pass < rotationBytes.Length; pass++)
{
    for (var i = 0; i < Sets; i++)
    {
        if (Compile(setArgs[i], Requests + 1 + pass * Sets + i) is { } error)
        {
            Console.Error.WriteLine(error);
            return 1;
        }
    }
    process.Refresh();
    rotationBytes[pass] = process.WorkingSet64;
    Console.WriteLine($"Pass {pass + 1} over {Sets} analyzer sets: worker working set {rotationBytes[pass] >> 20} MB");
}
stdin.Close();
process.WaitForExit();

var rotationGrowth = rotationBytes[^1] - rotationBytes[0];
if (rotationGrowth > MaxRotationGrowthBytes)
{
    Console.Error.WriteLine($"Worker grew {rotationGrowth >> 20} MB going around {Sets} analyzer sets {rotationBytes.Length - 1} more times, more than {MaxRotationGrowthBytes >> 20} MB.");
    return 1;
}
return 0;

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
