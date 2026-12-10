using System;
using System.Buffers.Binary;
using System.IO;
using System.Security.Cryptography;
using System.Text;
using RulesCsharp.Tests;

// Apple Silicon kills an app whose code signature doesn't match its pages. The apphost template is
// signed by Microsoft, so stamping the app name into it must leave a fresh ad hoc signature behind.
// net8.0 takes its apphost from the 8.0 pack but is still signed with the newest SDK's HostModel.
int failed = 0;
foreach (var (name, dll) in new[] { ("osx_arm64_app", "app.dll"), ("osx_arm64_net8_app", "net8_app.dll") })
    failed += Check(name, dll);
return failed == 0 ? 0 : 1;

static int Check(string name, string dll)
{
    var bin = Runfiles.Find(name, key => key.EndsWith($"tests/integration/{name}_bin", StringComparison.Ordinal));
    var bytes = File.ReadAllBytes(bin);
    var span = bytes.AsSpan();

    if (BinaryPrimitives.ReadUInt32LittleEndian(span) != 0xfeedfacf)
        return Fail($"{name}: not a 64-bit Mach-O file");
    if (span.IndexOf(Encoding.UTF8.GetBytes(dll)) < 0)
        return Fail($"{name}: patched assembly name {dll} not found");

    // mach_header_64 is 32 bytes. LC_CODE_SIGNATURE (0x1d) points at the signature SuperBlob.
    uint ncmds = BinaryPrimitives.ReadUInt32LittleEndian(span[16..]);
    int offset = 32;
    int sigOff = -1;
    for (uint i = 0; i < ncmds; i++)
    {
        uint cmd = BinaryPrimitives.ReadUInt32LittleEndian(span[offset..]);
        if (cmd == 0x1d)
            sigOff = (int)BinaryPrimitives.ReadUInt32LittleEndian(span[(offset + 8)..]);
        offset += (int)BinaryPrimitives.ReadUInt32LittleEndian(span[(offset + 4)..]);
    }
    if (sigOff < 0)
        return Fail("no LC_CODE_SIGNATURE");

    // Signature blobs are big endian. Find the CodeDirectory (slot 0, magic 0xfade0c02).
    var sig = span[sigOff..];
    if (BinaryPrimitives.ReadUInt32BigEndian(sig) != 0xfade0cc0)
        return Fail("signature is not a SuperBlob");
    int cdOff = -1;
    uint count = BinaryPrimitives.ReadUInt32BigEndian(sig[8..]);
    for (int i = 0; i < count; i++)
    {
        var entry = sig[(12 + 8 * i)..];
        if (BinaryPrimitives.ReadUInt32BigEndian(entry) == 0)
            cdOff = (int)BinaryPrimitives.ReadUInt32BigEndian(entry[4..]);
    }
    if (cdOff < 0 || BinaryPrimitives.ReadUInt32BigEndian(sig[cdOff..]) != 0xfade0c02)
        return Fail("no CodeDirectory");

    var cd = sig[cdOff..];
    uint flags = BinaryPrimitives.ReadUInt32BigEndian(cd[12..]);
    int hashOffset = (int)BinaryPrimitives.ReadUInt32BigEndian(cd[16..]);
    uint codeSlots = BinaryPrimitives.ReadUInt32BigEndian(cd[28..]);
    int codeLimit = (int)BinaryPrimitives.ReadUInt32BigEndian(cd[32..]);
    int hashSize = cd[36];
    int hashType = cd[37];
    int pageSize = 1 << cd[39];

    if (hashType != 2 || hashSize != 32)
        return Fail($"unexpected hash type {hashType} size {hashSize}");

    int bad = 0;
    for (int page = 0; page < codeSlots; page++)
    {
        int start = page * pageSize;
        int length = Math.Min(pageSize, codeLimit - start);
        var expected = cd.Slice(hashOffset + page * hashSize, hashSize);
        if (!SHA256.HashData(span.Slice(start, length)).AsSpan().SequenceEqual(expected))
        {
            Console.WriteLine($"page {page} at offset {start} does not match its signed hash");
            bad++;
        }
    }
    if (bad > 0)
        return Fail($"{bad} of {codeSlots} pages do not match the code signature");

    const uint CsAdhoc = 0x2;
    if ((flags & CsAdhoc) == 0)
        return Fail($"CodeDirectory flags 0x{flags:x} lack CS_ADHOC, so the binary still carries the template's signature");

    Console.WriteLine($"PASSED: {codeSlots} pages match an ad hoc signature in {bin}");
    return 0;
}

static int Fail(string message)
{
    Console.WriteLine("FAILED: " + message);
    return 1;
}
