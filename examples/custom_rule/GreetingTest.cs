using System;

namespace RulesCsharp.Examples;

public static class GreetingTest
{
    public static int Main()
    {
        if (Greeting.Text != "Hello from a custom rule")
        {
            Console.Error.WriteLine($"Assertion failed: got '{Greeting.Text}'");
            return 1;
        }
        return 0;
    }
}
