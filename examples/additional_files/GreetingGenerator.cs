using System.Linq;
using Microsoft.CodeAnalysis;

namespace Examples.AdditionalFiles;

// Writes the text of greeting.txt into Greeting.Text, so the generated code shows the compile read the file.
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
                $"namespace Examples.AdditionalFiles {{ public static class Greeting {{ public const string Text = \"{texts.FirstOrDefault() ?? "missing"}\"; }} }}"));
    }
}
