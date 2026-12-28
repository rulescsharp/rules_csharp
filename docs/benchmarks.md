# Bazel and dotnet build on 1,000 libraries

`tools/bench/scale/compare_dotnet.py` generates a workspace of 1,000 C# libraries in 10 layers with 3 direct
dependencies per library. Each library gets a `csharp_library` target and a matching csproj over the same
sources, all targeting net10.0. `Directory.Build.props` sets `Nullable` and `ImplicitUsings` to `enable`,
which matches the rules_csharp defaults. The csproj files build through `bench.slnx`.

Each run measures four builds on each side:

- Clean: Bazel starts from a fresh output base with a warm repository cache and no disk cache. `dotnet build`
  starts after every bin and obj directory is removed and the build servers are shut down. Restore runs before
  the timed `dotnet build`, which uses `--no-restore`, so restore time is not included.
- No-op: the build right after a finished build, with nothing changed.
- Incremental, leaf library edited: a method body changes in `l00/lib0000/Helper.cs`, a library in the first
  layer that many others depend on.
- Incremental, root library edited: a method body changes in `l09/lib0999/Helper.cs`, a library in the last
  layer that nothing depends on.

Both sides build `//...` or the whole solution. Each cell is the median of 3 runs.

Measured on Dec 28 2026 at 72587cd with Bazel 9.4.0 and .NET SDK 10.0.116 on Debian 13 x86_64, Intel Xeon, 8 cores:

```
python3 tools/bench/scale/compare_dotnet.py
```

| Build | dotnet build | Bazel |
| --- | ---: | ---: |
| Clean | 55.06 s | 29.93 s |
| No-op | 30.37 s | 1.79 s |
| Incremental, leaf library edited | 31.09 s | 0.99 s |
| Incremental, root library edited | 31.18 s | 0.72 s |

Pass `--dotnet PATH` to use a specific dotnet, `--runs N` to change the number of runs and `--json PATH` to
write every sample.
