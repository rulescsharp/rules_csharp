namespace IntegrationTests;

public static class LibContent
{
    public static string Read(string path) =>
        System.IO.File.ReadAllText(System.IO.Path.Combine(System.AppContext.BaseDirectory, path)).Trim();
}
