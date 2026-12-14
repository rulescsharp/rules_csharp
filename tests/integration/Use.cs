namespace RazorLib;

// Resolves only when Hello.razor compiles as RazorLib.Hello.
public static class Use
{
    public static readonly System.Type Component = typeof(Hello);
}
