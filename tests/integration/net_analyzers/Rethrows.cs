namespace IntegrationTests.NetAnalyzers;

public static class Rethrows
{
    public static int Parse(string text)
    {
        try
        {
            return int.Parse(text);
        }
        catch (System.FormatException e)
        {
            throw e;
        }
    }
}
