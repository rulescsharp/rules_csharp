using System;
using System.Linq;
using System.Reflection;

#if EXPECT_RAZOR
var expected = new[] { "razor_lib" };
#elif EXPECT_NONE
var expected = Array.Empty<string>();
#else
var expected = new[] { "Microsoft.AspNetCore.OpenApi", "MvcLib", "MvcMiddle" };
#endif

var actual = Assembly.GetExecutingAssembly()
    .GetCustomAttributesData()
    .Where(a => a.AttributeType.FullName == "Microsoft.AspNetCore.Mvc.ApplicationParts.ApplicationPartAttribute")
    .Select(a => (string)a.ConstructorArguments[0].Value!)
    .OrderBy(a => a, StringComparer.Ordinal)
    .ToArray();

if (!actual.SequenceEqual(expected))
{
    Console.Error.WriteLine("Expected application parts: [" + string.Join(", ", expected) + "], got: [" + string.Join(", ", actual) + "]");
    return 1;
}
return 0;
