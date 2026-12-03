using System;
using IntegrationTests;

// The runtime reads file and line for a frame from the pdb next to that frame's dll.
try
{
    Thrower.Boom();
}
catch (InvalidOperationException e)
{
    var frame = Array.Find(e.StackTrace!.Split('\n'), l => l.Contains("Thrower.Boom"));
    if (frame == null || !frame.Contains("Thrower.cs:line "))
    {
        Console.WriteLine("FAILED: the library frame has no file and line:\n" + e.StackTrace);
        return 1;
    }
    Console.WriteLine("PASSED: " + frame.Trim());
    return 0;
}

Console.WriteLine("FAILED: Thrower.Boom did not throw.");
return 1;
