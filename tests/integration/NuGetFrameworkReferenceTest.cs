using System;
using System.IO;
using IntegrationTests;

public static class NuGetFrameworkReferenceTest
{
    public static int Main()
    {
        if (NuGetFrameworkReferenceLib.Scheme() != "https")
        {
            Console.Error.WriteLine("Unexpected request scheme");
            return 1;
        }
        var path = Path.Combine(AppContext.BaseDirectory, "nuget_framework_reference_test.runtimeconfig.json");
        var config = File.ReadAllText(path);
        if (!config.Contains("\"Microsoft.AspNetCore.App\""))
        {
            Console.Error.WriteLine("Missing Microsoft.AspNetCore.App in runtimeconfig.json: " + config);
            return 1;
        }
        return 0;
    }
}
