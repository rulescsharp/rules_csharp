namespace RazorSameNameUse;

// Each name only resolves when its component compiled.
public static class Components
{
    public static readonly System.Type[] Types = [typeof(RazorSameName.Hello), typeof(RazorSameName.Sub.Hello)];
}
