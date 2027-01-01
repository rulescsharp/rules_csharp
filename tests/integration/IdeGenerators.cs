using Microsoft.AspNetCore.Builder;
using Microsoft.Extensions.Configuration;

public class IdeGeneratorOptions
{
    public string Name { get; set; } = "";
}

public static class IdeGenerators
{
    public static void Configure(WebApplication app)
    {
        app.MapGet("/hello", (string name) => "Hello " + name);
        var options = new IdeGeneratorOptions();
        app.Configuration.GetSection("Options").Bind(options);
    }
}
