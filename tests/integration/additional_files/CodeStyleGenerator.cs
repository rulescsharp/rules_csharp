using System.Linq;
using Microsoft.CodeAnalysis;

namespace IntegrationTests.AdditionalFiles;

// Stores the code style properties the compiler read in the compiled assembly.
[Generator]
public sealed class CodeStyleGenerator : IIncrementalGenerator
{
    public void Initialize(IncrementalGeneratorInitializationContext context)
    {
        context.RegisterSourceOutput(context.CompilationProvider.Combine(context.AnalyzerConfigOptionsProvider), (output, pair) =>
        {
            var options = pair.Right.GlobalOptions;
            var level = options.TryGetValue("build_property.EffectiveAnalysisLevelStyle", out var l) ? l : "<missing>";
            var severity = options.TryGetValue("build_property.EnableCodeStyleSeverity", out var s) ? s : "<missing>";
            output.AddSource(
                "CodeStyleProperties.g.cs",
                "namespace " + pair.Left.AssemblyName + " { public static class CodeStyleProperties { public static readonly string Value = \"" + level + "|" + severity + "\"; } }");
        });
    }
}
