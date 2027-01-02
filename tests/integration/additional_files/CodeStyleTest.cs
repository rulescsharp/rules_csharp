using System;

static void Check(string name, string actual, string expected)
{
    if (actual != expected)
    {
        throw new Exception($"{name}: expected '{expected}', got '{actual}'.");
    }
}

Check("code style on", code_style_on.CodeStyleProperties.Value, "8.0|");
Check("code style on, newest framework", code_style_on_newest.CodeStyleProperties.Value, "11.0|");
Check("code style off", code_style_off.CodeStyleProperties.Value, "<missing>|<missing>");
return 0;
