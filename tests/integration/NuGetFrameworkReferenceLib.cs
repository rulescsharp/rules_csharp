namespace IntegrationTests;

public static class NuGetFrameworkReferenceLib
{
    public static string Scheme()
    {
        var context = new Microsoft.AspNetCore.Http.DefaultHttpContext();
        context.Request.Scheme = "https";
        return context.Request.Scheme;
    }
}
