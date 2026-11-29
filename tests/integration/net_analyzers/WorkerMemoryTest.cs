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

var lines = File.ReadAllLines(Runfiles.Find("worker_files.txt", k => k.EndsWith("tests/integration/net_analyzers/worker_files.txt", StringComparison.Ordinal)))
    .Select(l => l.Split(' ', 2))
    .ToList();
string Rlocation(string path) => Runfiles.All[path];
var worker = Rlocation(lines.Single(l => l[0] == "worker")[1]);
var roslynDir = Path.GetDirectoryName(Rlocation(lines.First(l => l[0] == "roslyn")[1]))!;
var source = Runfiles.Find("Rethrows.cs", k => k.EndsWith("tests/integration/net_analyzers/Rethrows.cs", StringComparison.Ordinal));
var outDir = Directory.CreateTempSubdirectory().FullName;

var compileArgs = new List<string> { "-target:library", "-nologo", "-nostdlib", "-out:" + Path.Combine(outDir, "Rethrows.dll"), source };
compileArgs.AddRange(lines.Where(l => l[0] == "analyzer").Select(l => "-analyzer:" + Rlocation(l[1])));
compileArgs.AddRange(lines.Where(l => l[0] == "ref").Select(l => "-r:" + Rlocation(l[1])));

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

long firstBytes = 0;
for (var id = 1; id <= Requests; id++)
{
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
    WriteVarint(body, (ulong)id);
    WriteVarint(stdin, (ulong)body.Length);
    body.WriteTo(stdin);
    stdin.Flush();

    // WorkResponse: int32 exit_code = 1, string output = 2, int32 request_id = 3.
    var response = new byte[ReadVarint(stdout)];
    stdout.ReadExactly(response);
    var text = Encoding.UTF8.GetString(response);
    if (!text.Contains("CA2200"))
    {
        Console.Error.WriteLine($"Request {id}: expected the SDK's CA2200 warning, got: {text}");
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
stdin.Close();
process.WaitForExit();
if (growth > MaxGrowthBytes)
{
    Console.Error.WriteLine($"Worker grew {growth >> 20} MB over {Requests - 50} compiles, more than {MaxGrowthBytes >> 20} MB.");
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
