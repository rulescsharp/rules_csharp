namespace Tests.Analysis;

public class LibA
{
    public static string Value => "A";

#if NET9_0_OR_GREATER
    public static string Framework => "net9.0 or newer";
#endif
}
