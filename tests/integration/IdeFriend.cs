using System;
using System.Globalization;
using System.IO;
using System.Resources;
using IntegrationTests;

// IdeSecret is internal to ide_secret, which lets this assembly see it. The resources keep the names Bazel embeds them under.
var strings = new ResourceManager("ide_friend.IdeStrings", typeof(Program).Assembly);
using var data = new StreamReader(typeof(Program).Assembly.GetManifestResourceStream("ide_friend.$(Data)@'x';(1).txt")!);
Console.WriteLine($"{IdeSecret.Word} {strings.GetString("Greeting", CultureInfo.InvariantCulture)} {strings.GetString("Greeting", new CultureInfo("fr"))} {data.ReadToEnd().Trim()}");
