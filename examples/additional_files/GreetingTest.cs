using System;
using Examples.AdditionalFiles;

// Greeting.Text comes from greeting.txt through the generator.
var text = Greeting.Text;
if (text != "Hello from an additional file")
{
    Console.WriteLine($"FAILED: expected the text of greeting.txt, got '{text}'");
    return 1;
}
Console.WriteLine("PASSED: the generator read greeting.txt");
return 0;
