using System;
using System.IO;
using RulesCsharp.Runfiles;

var path = Runfiles.Create().Rlocation("_main/runfiles_env/payload.txt");
if (path == null)
{
    Console.Error.WriteLine("payload.txt is not in the runfiles");
    return 1;
}
Console.Write(File.ReadAllText(path).Trim());
return 0;
