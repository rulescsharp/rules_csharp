# dotnet build conformance

`tests/conformance/corpus.sh` also builds five pinned open-source repositories and writes the pass rates for each repository to the CI job summary. These repositories are known to build only in part.

Templates from `dotnet new` with the toolchain's .NET SDK 10.0.116, Linux x86_64, 2026-12-28.
Each project gets the BUILD files that `sync --from-csproj` writes, with no edits.
Compiler inputs match when the normalized csc command line of `dotnet build` equals the CSharpCompile action from `bazel aquery`.
That is the strictest check, and the differences listed below are the gaps left to close.

| Template | dotnet build | Bazel build, no hand edits | Compiler inputs match | Notes |
| --- | --- | --- | --- | --- |
| console | yes | yes | no |  |
| classlib | yes | yes | no |  |
| web | yes | yes | no |  |
| webapi | yes | yes | no |  |
| worker | yes | yes | no |  |
| grpc | yes | no | no | Bazel build failed: Services/GreeterService.cs(5,63): error CS0246: The type or namespace name 'Greeter' could not be found (are you missing a using directive or an assembly reference?) |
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
| Bazel build, no hand edits | 14 of 15 | 93% |
| Compiler inputs match | 0 of 15 | 0% |

## Compiler input differences

### console

```
dotnet only: features:interceptorsnamespaces=microsoft.extensions.validation.generated
dotnet only: warnaserror+:nu1605,syslib0011
```

### classlib

```
dotnet only: features:interceptorsnamespaces=microsoft.extensions.validation.generated
dotnet only: warnaserror+:nu1605,syslib0011
```

### web

```
dotnet only: analyzer:Microsoft.AspNetCore.Analyzers.dll
dotnet only: analyzer:Microsoft.AspNetCore.Mvc.Analyzers.dll
dotnet only: analyzer:Microsoft.AspNetCore.Razor.Utilities.Shared.dll
dotnet only: analyzer:Microsoft.CodeAnalysis.Razor.Compiler.dll
dotnet only: analyzer:Microsoft.Extensions.ObjectPool.dll
dotnet only: features:use-roslyn-tokenizer=true
dotnet only: warnaserror+:nu1605,syslib0011
```

### webapi

```
dotnet only: analyzer:Microsoft.AspNetCore.Analyzers.dll
dotnet only: analyzer:Microsoft.AspNetCore.Mvc.Analyzers.dll
dotnet only: analyzer:Microsoft.AspNetCore.Razor.Utilities.Shared.dll
dotnet only: analyzer:Microsoft.CodeAnalysis.Razor.Compiler.dll
dotnet only: analyzer:Microsoft.Extensions.ObjectPool.dll
dotnet only: features:use-roslyn-tokenizer=true
dotnet only: src:WebApi.MvcApplicationPartsAssemblyInfo.cs
dotnet only: warnaserror+:nu1605,syslib0011
```

### worker

```
dotnet only: analyzer:Microsoft.Extensions.Logging.Generators.dll
dotnet only: analyzer:Microsoft.Extensions.Options.SourceGeneration.dll
dotnet only: features:interceptorsnamespaces=microsoft.extensions.validation.generated
dotnet only: warnaserror+:nu1605,syslib0011
```

### webapp

```
dotnet only: analyzer:Microsoft.AspNetCore.Analyzers.dll
dotnet only: analyzer:Microsoft.AspNetCore.Mvc.Analyzers.dll
bazel only: analyzerconfig:.editorconfig
dotnet only: warnaserror+:nu1605,syslib0011
```

### blazor

```
dotnet only: analyzer:Microsoft.AspNetCore.Analyzers.dll
dotnet only: analyzer:Microsoft.AspNetCore.Mvc.Analyzers.dll
bazel only: analyzerconfig:.editorconfig
dotnet only: src:EmbeddedAttribute.cs
dotnet only: src:ValidatableTypeAttribute.cs
dotnet only: warnaserror+:nu1605,syslib0011
```

### blazorwasm

```
dotnet only: analyzer:ILLink.CodeFixProvider.dll
dotnet only: analyzer:ILLink.RoslynAnalyzer.dll
dotnet only: analyzer:Microsoft.AspNetCore.Components.Analyzers.dll
dotnet only: analyzer:Microsoft.Extensions.Logging.Generators.dll
dotnet only: analyzer:Microsoft.Extensions.Options.SourceGeneration.dll
dotnet only: analyzer:Microsoft.Extensions.Validation.ValidationsGenerator.dll
bazel only: analyzerconfig:.editorconfig
dotnet only: features:interceptorsnamespaces=microsoft.aspnetcore.http.generated;microsoft.extensions.validation.generated
dotnet only: platform:anycpu
dotnet only: reference:Microsoft.DotNet.HotReload.WebAssembly.Browser.dll
dotnet only: src:EmbeddedAttribute.cs
dotnet only: src:ValidatableTypeAttribute.cs
dotnet only: warnaserror+:nu1605,syslib0011
```

### xunit

```
dotnet only: analyzer:xunit.analyzers.dll
dotnet only: analyzer:xunit.analyzers.fixes.dll
dotnet only: features:interceptorsnamespaces=microsoft.extensions.validation.generated
dotnet only: src:Microsoft.NET.Test.Sdk.Program.cs
dotnet only: target:exe
bazel only: target:library
dotnet only: warnaserror+:nu1605,syslib0011
```

### nunit

```
dotnet only: features:interceptorsnamespaces=microsoft.extensions.validation.generated
dotnet only: src:Microsoft.NET.Test.Sdk.Program.cs
dotnet only: target:exe
bazel only: target:library
dotnet only: warnaserror+:nu1605,syslib0011
```

### mstest

```
dotnet only: analyzer:MSTest.Analyzers.CodeFixes.dll
dotnet only: analyzer:MSTest.Analyzers.dll
dotnet only: analyzerconfig:mstest-default.globalconfig
dotnet only: features:interceptorsnamespaces=microsoft.extensions.validation.generated
dotnet only: src:Microsoft.NET.Test.Sdk.Program.cs
dotnet only: target:exe
bazel only: target:library
dotnet only: warnaserror+:nu1605,syslib0011
```

### mvc

```
dotnet only: analyzer:Microsoft.AspNetCore.Analyzers.dll
dotnet only: analyzer:Microsoft.AspNetCore.Mvc.Analyzers.dll
bazel only: analyzerconfig:.editorconfig
dotnet only: warnaserror+:nu1605,syslib0011
```

### razorclasslib

```
dotnet only: analyzer:Microsoft.AspNetCore.Components.Analyzers.dll
dotnet only: analyzer:Microsoft.Extensions.Logging.Generators.dll
dotnet only: analyzer:Microsoft.Extensions.Options.SourceGeneration.dll
dotnet only: analyzer:Microsoft.Extensions.Validation.ValidationsGenerator.dll
bazel only: analyzerconfig:.editorconfig
dotnet only: features:interceptorsnamespaces=microsoft.extensions.validation.generated
dotnet only: src:EmbeddedAttribute.cs
dotnet only: src:ValidatableTypeAttribute.cs
dotnet only: warnaserror+:nu1605,syslib0011
```

### webapiaot

```
dotnet only: analyzer:ILLink.CodeFixProvider.dll
dotnet only: analyzer:ILLink.RoslynAnalyzer.dll
dotnet only: analyzer:Microsoft.AspNetCore.Analyzers.dll
dotnet only: analyzer:Microsoft.AspNetCore.Http.RequestDelegateGenerator.dll
dotnet only: analyzer:Microsoft.AspNetCore.Mvc.Analyzers.dll
dotnet only: analyzer:Microsoft.AspNetCore.Razor.Utilities.Shared.dll
dotnet only: analyzer:Microsoft.CodeAnalysis.Razor.Compiler.dll
dotnet only: analyzer:Microsoft.Extensions.Configuration.Binder.SourceGeneration.dll
dotnet only: analyzer:Microsoft.Extensions.ObjectPool.dll
dotnet only: features:interceptorsnamespaces=microsoft.aspnetcore.http.generated;microsoft.aspnetcore.openapi.generated;microsoft.extensions.configuration.binder.sourcegeneration;microsoft.extensions.validation.generated
bazel only: features:interceptorsnamespaces=microsoft.aspnetcore.openapi.generated;microsoft.extensions.validation.generated
dotnet only: features:use-roslyn-tokenizer=true
dotnet only: src:WebApiAot.MvcApplicationPartsAssemblyInfo.cs
dotnet only: warnaserror+:nu1605,syslib0011
```
