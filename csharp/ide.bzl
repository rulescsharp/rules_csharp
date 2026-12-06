"""The csharp_ide aspect, which describes each C# target for IDE project files.

`@rules_csharp//csharp:sync` builds patterns with this aspect and writes a `<name>.bazel.csproj` from each
description, so C# Dev Kit, Rider and Visual Studio compile the sources the way Bazel does.
"""

load("//csharp/private:ide.bzl", _CSharpIdeInfo = "CSharpIdeInfo", _csharp_ide = "csharp_ide")

CSharpIdeInfo = _CSharpIdeInfo
csharp_ide = _csharp_ide
