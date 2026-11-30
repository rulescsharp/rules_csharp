using System;
using System.Reflection;
using System.Runtime.Versioning;
using Microsoft.Extensions.Primitives;

public static class LibFolderTest
{
    public static int Main()
    {
        var framework = typeof(StringValues).Assembly.GetCustomAttribute<TargetFrameworkAttribute>()?.FrameworkName;
        Console.WriteLine($"{new StringValues(new[] { "a", "b" })} from {framework}");
        return framework == ".NETCoreApp,Version=v10.0" ? 0 : 1;
    }
}
