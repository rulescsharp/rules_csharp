using System;
using System.IO;

namespace IntegrationTests;

public static class ContentLayoutTest
{
    static readonly (string Path, string Text)[] Expected =
    {
        ("dir_a/config.json", "{\"from\": \"dir_a\"}"),
        ("dir_b/config.json", "{\"from\": \"dir_b\"}"),
        ("shared.txt", "from app"),
        ("top.txt", "top"),
        ("wwwroot/css/app.css", "body { color: green; }"),
        ("cfg/lib.txt", "from lib"),
        ("renamed.txt", "two"),
        ("cfg/imported.txt", "from import"),
    };

    public static int Main()
    {
        var failed = 0;
        foreach (var (path, text) in Expected)
        {
            var full = Path.Combine(AppContext.BaseDirectory, path);
            var actual = File.Exists(full) ? File.ReadAllText(full).Trim() : null;
            Console.WriteLine($"{path}: {actual ?? "missing"}");
            if (actual != text)
            {
                failed++;
            }
        }
        // The library finds its own content next to the app, as it does under dotnet build.
        if (LibContent.Read("cfg/lib.txt") != "from lib")
        {
            failed++;
        }
        return failed == 0 ? 0 : 1;
    }
}
