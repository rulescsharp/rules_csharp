using System;
using IntegrationTests.AdditionalFiles;

// The text comes from greeting.txt through the generator, so it fails if the compile didn't read the file.
var text = Greeting.Text;
if (text != "hello from an additional file")
{
    Console.WriteLine($"FAILED: expected the text of greeting.txt, got '{text}'.");
    return 1;
}

Console.WriteLine("PASSED: a generator reads an additional file.");
return 0;
