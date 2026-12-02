using System.Reflection;
using System.Runtime.Versioning;

namespace Tests.Analysis;

// The net8.0 build of LibA lacks Framework, so this compiles only against the copy built for the
// app's framework, and runs only if the app loads that same copy.
public static class TwoFrameworksApp
{
    public static int Main()
    {
        var app = Assembly.GetEntryAssembly()!.GetCustomAttribute<TargetFrameworkAttribute>()!.FrameworkName;
        var lib = typeof(LibA).Assembly.GetCustomAttribute<TargetFrameworkAttribute>()!.FrameworkName;
        System.Console.WriteLine($"{LibA.Framework}, app {app}, lib_a {lib}");
        return app == lib ? 0 : 1;
    }
}
