# dotnet build conformance

`tests/conformance/corpus.sh` also builds five pinned open-source repositories and writes the pass rates for each repository to the CI job summary. These repositories are known to build only in part.

Templates from `dotnet new` with the toolchain's .NET SDK 10.0.116, Linux x86_64, 2026-12-31.
Each project gets the BUILD files that `sync --from-csproj` writes, with no edits.
Compiler inputs match when the normalized csc command line of `dotnet build` equals the CSharpCompile action from `bazel aquery`.
That is the strictest check, and the differences listed below are the gaps left to close.

| Template | dotnet build | Bazel build, no hand edits | Compiler inputs match | Notes |
| --- | --- | --- | --- | --- |
| console | yes | yes | yes |  |
| classlib | yes | yes | yes |  |
| web | yes | yes | no |  |
| webapi | yes | yes | no |  |
| worker | yes | yes | yes |  |
| grpc | yes | yes | no |  |
| webapp | yes | yes | no |  |
| blazor | yes | yes | no |  |
| blazorwasm | yes | yes | no |  |
| xunit | yes | yes | no |  |
| nunit | yes | yes | no |  |
| mstest | yes | yes | no |  |
| mvc | yes | yes | no |  |
| razorclasslib | yes | yes | no |  |
| webapiaot | yes | yes | no |  |

| Check | Passed | Rate |
| --- | --- | --- |
| dotnet build | 15 of 15 | 100% |
| Bazel build, no hand edits | 15 of 15 | 100% |
| Compiler inputs match | 3 of 15 | 20% |

## Compiler input differences

### web

```
dotnet only: analyzer:Microsoft.AspNetCore.Razor.Utilities.Shared.dll
dotnet only: analyzer:Microsoft.CodeAnalysis.Razor.Compiler.dll
dotnet only: analyzer:Microsoft.Extensions.ObjectPool.dll
dotnet only: features:use-roslyn-tokenizer=true
```

### webapi

```
dotnet only: analyzer:Microsoft.AspNetCore.Razor.Utilities.Shared.dll
dotnet only: analyzer:Microsoft.CodeAnalysis.Razor.Compiler.dll
dotnet only: analyzer:Microsoft.Extensions.ObjectPool.dll
dotnet only: features:use-roslyn-tokenizer=true
dotnet only: src:WebApi.MvcApplicationPartsAssemblyInfo.cs
```

### grpc

```
dotnet only: analyzer:Microsoft.AspNetCore.Razor.Utilities.Shared.dll
dotnet only: analyzer:Microsoft.CodeAnalysis.Razor.Compiler.dll
dotnet only: analyzer:Microsoft.Extensions.ObjectPool.dll
dotnet only: features:use-roslyn-tokenizer=true
bazel only: reference:GrpcService_cs_proto.ref.dll
dotnet only: src:Greet.cs
dotnet only: src:GreetGrpc.cs
bazel ran 2 CSharpCompile actions, only the first was compared
```

### webapp

```
bazel only: analyzerconfig:.editorconfig
```

### blazor

```
bazel only: analyzerconfig:.editorconfig
dotnet only: src:EmbeddedAttribute.cs
dotnet only: src:ValidatableTypeAttribute.cs
```

### blazorwasm

```
dotnet only: analyzer:ILLink.CodeFixProvider.dll
dotnet only: analyzer:ILLink.RoslynAnalyzer.dll
bazel only: analyzerconfig:.editorconfig
dotnet only: features:interceptorsnamespaces=microsoft.aspnetcore.http.generated;microsoft.extensions.validation.generated
bazel only: features:interceptorsnamespaces=microsoft.extensions.validation.generated
dotnet only: platform:anycpu
dotnet only: reference:Microsoft.DotNet.HotReload.WebAssembly.Browser.dll
dotnet only: src:EmbeddedAttribute.cs
dotnet only: src:ValidatableTypeAttribute.cs
```

### xunit

```
dotnet only: src:Microsoft.NET.Test.Sdk.Program.cs
dotnet only: target:exe
bazel only: target:library
```

### nunit

```
dotnet only: src:Microsoft.NET.Test.Sdk.Program.cs
dotnet only: target:exe
bazel only: target:library
```

### mstest

```
dotnet only: src:Microsoft.NET.Test.Sdk.Program.cs
dotnet only: target:exe
bazel only: target:library
```

### mvc

```
bazel only: analyzerconfig:.editorconfig
```

### razorclasslib

```
bazel only: analyzerconfig:.editorconfig
dotnet only: src:EmbeddedAttribute.cs
dotnet only: src:ValidatableTypeAttribute.cs
```

### webapiaot

```
dotnet only: analyzer:ILLink.CodeFixProvider.dll
dotnet only: analyzer:ILLink.RoslynAnalyzer.dll
dotnet only: analyzer:Microsoft.AspNetCore.Http.RequestDelegateGenerator.dll
dotnet only: analyzer:Microsoft.AspNetCore.Razor.Utilities.Shared.dll
dotnet only: analyzer:Microsoft.CodeAnalysis.Razor.Compiler.dll
dotnet only: analyzer:Microsoft.Extensions.Configuration.Binder.SourceGeneration.dll
dotnet only: analyzer:Microsoft.Extensions.ObjectPool.dll
dotnet only: features:interceptorsnamespaces=microsoft.aspnetcore.http.generated;microsoft.aspnetcore.openapi.generated;microsoft.extensions.configuration.binder.sourcegeneration;microsoft.extensions.validation.generated
bazel only: features:interceptorsnamespaces=microsoft.aspnetcore.openapi.generated;microsoft.extensions.validation.generated
dotnet only: features:use-roslyn-tokenizer=true
dotnet only: src:WebApiAot.MvcApplicationPartsAssemblyInfo.cs
```
