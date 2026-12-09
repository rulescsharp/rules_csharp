// The built-in SDKs ship the latest runtime patch, so an app gets current security fixes.
var expected = new Version(10, 0, 16);
if (Environment.Version < expected)
{
    Console.Error.WriteLine($"Expected runtime {expected} or later, got {Environment.Version}");
    return 1;
}
return 0;
