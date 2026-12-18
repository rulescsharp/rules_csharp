using System.Text.RegularExpressions;

namespace RulesCsharp.Examples.Razor;

// Other source generators run in the same compile as the Razor one.
public partial class Hello
{
    [GeneratedRegex(@"\s+")]
    private static partial Regex Spaces();
}
