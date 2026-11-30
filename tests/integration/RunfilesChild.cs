using System;
using System.IO;
using RulesCsharp.Runfiles;

var path = Runfiles.Create().Rlocation("_main/tests/integration/runfiles_payload.txt");
Console.Write(path != null ? File.ReadAllText(path).Trim() : "payload not found");
