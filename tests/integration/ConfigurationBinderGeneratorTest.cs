using System;
using System.Collections.Generic;
using Microsoft.Extensions.Configuration;

namespace IntegrationTests;

// With trim and AOT analysis as errors, Get<T>() compiles only when the binder's own generator intercepts it.
public static class ConfigurationBinderGeneratorTest
{
    public sealed class Settings
    {
        public int Port { get; set; }
    }

    public static int Main()
    {
        var config = new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?> { ["Port"] = "8080" })
            .Build();
        var port = config.Get<Settings>()?.Port;
        Console.WriteLine($"port={port}");
        return port == 8080 ? 0 : 1;
    }
}
