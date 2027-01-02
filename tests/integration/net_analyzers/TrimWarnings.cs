using System.Diagnostics.CodeAnalysis;

public static class TrimWarnings
{
    [RequiresUnreferencedCode("trim")]
    public static void Trim()
    {
    }

    [RequiresDynamicCode("aot")]
    public static void Aot()
    {
    }

    public static string Use()
    {
        Trim();
        Aot();
        return typeof(TrimWarnings).Assembly.Location;
    }
}
