extern alias Secret;

using System;
using System.Globalization;
using System.IO;
using System.Resources;
using IntegrationTests.AdditionalFiles;

// Ide.editorconfig suppresses CS0168 and the generated editorconfig suppresses CS0219 under warn_as_error = True.
int unusedUninit;
int unusedAssigned = 0;

// IdeSecret is internal to ide_secret, which lets this assembly see it under the alias Secret. The resources keep the names Bazel embeds them under.
var strings = new ResourceManager("ide_friend.IdeStrings", typeof(Program).Assembly);
using var data = new StreamReader(typeof(Program).Assembly.GetManifestResourceStream("ide_friend.$(Data)@'x';(1).txt")!);
Console.WriteLine($"{(Secret::IntegrationTests.IdeSecret.Word)} {strings.GetString("Greeting", CultureInfo.InvariantCulture)} {strings.GetString("Greeting", new CultureInfo("fr"))} {data.ReadToEnd().Trim()} {Greeting.Text}");
