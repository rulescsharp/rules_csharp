using System.Linq;
using Microsoft.CodeAnalysis;

namespace IntegrationTests.AdditionalFiles;

// Stores the trimming properties the compiler read from the generated config in the compiled assembly.
[Generator]
public sealed class TrimPropertiesGenerator : IIncrementalGenerator
{
    public void Initialize(IncrementalGeneratorInitializationContext context)
    {
        context.RegisterSourceOutput(context.CompilationProvider.Combine(context.AnalyzerConfigOptionsProvider), (output, pair) =>
        {
            var options = pair.Right.GlobalOptions;
            var names = new[] {
                "EnableAotAnalyzer",
                "EnableSingleFileAnalyzer",
                "EnableTrimAnalyzer",
                "IncludeAllContentForSelfExtract",
                "VerifyReferenceTrimCompatibility",
                "VerifyReferenceAotCompatibility",
            };
            var values = names.Select(name => options.TryGetValue("build_property." + name, out var value) ? name + "=" + value : name + "=<missing>");
            output.AddSource(
                "TrimProperties.g.cs",
                "namespace " + pair.Left.AssemblyName + " { public static class TrimProperties { public static readonly string Value = \"" + string.Join(";", values) + "\"; } }");
        });
    }
}
