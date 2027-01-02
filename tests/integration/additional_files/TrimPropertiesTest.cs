using System;

static void Check(string name, string actual, string expected)
{
    if (actual != expected)
    {
        throw new Exception($"{name}: expected '{expected}', got '{actual}'.");
    }
}

Check("aot", trim_aot.TrimProperties.Value,
    "EnableAotAnalyzer=true;EnableSingleFileAnalyzer=true;EnableTrimAnalyzer=true;IncludeAllContentForSelfExtract=;VerifyReferenceTrimCompatibility=;VerifyReferenceAotCompatibility=");
Check("net8.0", trim_net8.TrimProperties.Value,
    "EnableAotAnalyzer=;EnableSingleFileAnalyzer=;EnableTrimAnalyzer=true;IncludeAllContentForSelfExtract=;VerifyReferenceTrimCompatibility=<missing>;VerifyReferenceAotCompatibility=<missing>");
Check("trimmed", trim_disabled.TrimProperties.Value,
    "EnableAotAnalyzer=;EnableSingleFileAnalyzer=;EnableTrimAnalyzer=false;IncludeAllContentForSelfExtract=;VerifyReferenceTrimCompatibility=;VerifyReferenceAotCompatibility=");
Check("default", trim_default.TrimProperties.Value,
    "EnableAotAnalyzer=<missing>;EnableSingleFileAnalyzer=<missing>;EnableTrimAnalyzer=<missing>;IncludeAllContentForSelfExtract=<missing>;VerifyReferenceTrimCompatibility=<missing>;VerifyReferenceAotCompatibility=<missing>");
return 0;
