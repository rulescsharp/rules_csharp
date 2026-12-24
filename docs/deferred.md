# Deferred capabilities

rules_csharp builds, runs and tests C# projects with Bazel. The capabilities below are out of scope for now.
They stay deferred until adoption asks for them.

- F# and Visual Basic
- .NET Framework, Mono and Unity
- Building netstandard2.0 libraries, and producing or pushing NuGet packages
- Native AOT, trimming, single-file and ReadyToRun publishing
- MAUI, Android, iOS, WPF, Windows Forms and Blazor WebAssembly
- A Gazelle language extension (`sync --from-csproj` stays the bootstrap path)
- Running arbitrary MSBuild targets from NuGet packages
- WORKSPACE-based setups (Bzlmod only)
- Strong-name signing attributes (`additional_compiler_options` already covers it)

## Unlock triggers

Work on a deferred capability starts when any one of these happens:

- Three distinct outside accounts ask for the same capability.
- One identifiable organization or public project states in writing that it is blocked on it.
- An outside contributor submits a working implementation with tests.
