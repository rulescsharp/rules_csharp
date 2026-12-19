using System;
using System.IO;

// Content and None items that dotnet build copies next to the assembly, which sync --from-csproj writes to content.
foreach (var (path, text) in new[] { ("settings.json", "from settings"), ("notes.txt", "notes") })
{
    var full = Path.Combine(AppContext.BaseDirectory, path);
    var actual = File.Exists(full) ? File.ReadAllText(full) : "";
    Console.WriteLine($"{path}: {actual.Trim()}");
    if (!actual.Contains(text, StringComparison.Ordinal))
    {
        return 1;
    }
}
return 0;
