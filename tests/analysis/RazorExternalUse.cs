namespace RazorExternalUse;

// Resolves only when Parts/Badge.razor compiled as Widgets.Parts.Badge.
public static class Components
{
    public static readonly System.Type Badge = typeof(Widgets.Parts.Badge);
}
