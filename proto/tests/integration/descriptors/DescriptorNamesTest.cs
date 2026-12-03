using System;
using System.Collections.Generic;
using System.Linq;
using Google.Protobuf;
using Google.Protobuf.Reflection;

namespace RulesCsharp.IntegrationTests;

public static class DescriptorNamesTest
{
    private static int failures;

    // Rebuilds the files from their serialized form, the way a reflection consumer resolves dependencies by name.
    private static void Check(string expectedName, params FileDescriptor[] closure)
    {
        var last = closure[^1];
        if (last.Name != expectedName)
        {
            Console.Error.WriteLine($"expected {expectedName} but got {last.Name}");
            failures++;
            return;
        }
        try
        {
            var built = FileDescriptor.BuildFromByteStrings(closure.Select(f => f.SerializedData).ToList());
            if (built.Count != closure.Length || built[^1].Name != expectedName)
            {
                Console.Error.WriteLine($"{expectedName}: rebuilt {string.Join(", ", built.Select(f => f.Name))}");
                failures++;
            }
        }
        catch (Exception e)
        {
            Console.Error.WriteLine($"{expectedName}: {e.GetType().Name}: {e.Message}");
            failures++;
        }
    }

    public static int Main()
    {
        Check("tests/integration/descriptors/plain.proto", Descriptors.Plain.PlainReflection.Descriptor);
        Check("tests/integration/descriptors/gen.proto", Descriptors.Gen.GenReflection.Descriptor);
        Check(
            "tests/integration/descriptors/user.proto",
            Descriptors.Lib.LibReflection.Descriptor,
            Descriptors.User.UserReflection.Descriptor);
        Check("shop/lib.proto", Descriptors.Lib.LibReflection.Descriptor);
        Check("ext/thing.proto", Descriptors.Ext.ThingReflection.Descriptor);
        Check(
            "pfx/svc.proto",
            Descriptors.Svc.SvcMsgsReflection.Descriptor,
            Descriptors.Svc.SvcReflection.Descriptor);
        return failures == 0 ? 0 : 1;
    }
}
