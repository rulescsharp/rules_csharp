using System.Linq;
using Microsoft.CodeAnalysis;

namespace IntegrationTests.AdditionalFiles;

// Turns the text of greeting.txt into a constant, so the generated source shows the compile read the file.
[Generator]
public sealed class GreetingGenerator : IIncrementalGenerator
{
    public void Initialize(IncrementalGeneratorInitializationContext context)
    {
        var text = context.AdditionalTextsProvider
            .Where(file => System.IO.Path.GetFileName(file.Path) == "greeting.txt")
            .Select((file, token) => file.GetText(token)?.ToString().Trim());

        context.RegisterSourceOutput(text.Collect(), (output, texts) =>
            output.AddSource(
                "Greeting.g.cs",
                $"namespace IntegrationTests.AdditionalFiles {{ public static class Greeting {{ public const string Text = \"{texts.FirstOrDefault() ?? "missing"}\"; }} }}"));
    }
}
