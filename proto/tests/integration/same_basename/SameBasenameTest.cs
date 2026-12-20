using System;
using Google.Protobuf;

namespace RulesCsharp.IntegrationTests;

public static class SameBasenameTest
{
    public static int Main()
    {
        var v1 = Versioned.V1.Order.Parser.ParseFrom(new Versioned.V1.Order { Id = 7 }.ToByteArray());
        var v2 = Versioned.V2.Order.Parser.ParseFrom(new Versioned.V2.Order { Id = "seven" }.ToByteArray());
        var a = Versioned.A.Svc.Descriptor.FullName;
        var b = Versioned.B.Svc.Descriptor.FullName;
        if (v1.Id != 7 || v2.Id != "seven" || a != "versioned.a.Svc" || b != "versioned.b.Svc")
        {
            Console.Error.WriteLine($"unexpected: {v1} {v2} {a} {b}");
            return 1;
        }
        return 0;
    }
}
