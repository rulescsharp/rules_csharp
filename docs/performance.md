# Performance

## Analysis scaling

`tools/bench/scale` generates layered workspaces of C# libraries, 10 layers deep with 3 direct dependencies per
library, and measures analysis of `//...` with `--nobuild`. Analysis time is the "Load and analyze dependencies"
phase from the Bazel profile, and retained heap is `bazel info used-heap-size-after-gc` after that analysis.

Measured on Dec 27 2026 at 72587cd with Bazel 9.4.0 on Linux x86_64, 8 cores:

```
python3 tools/bench/scale/run.py --analysis-only
```

| Libraries | Analysis (s) | Retained heap (MB) |
| --- | ---: | ---: |
| 500 | 2.693 | 57.0 |
| 1000 | 2.976 | 63.0 |
| 2000 | 4.501 | 78.0 |
| 4000 | 6.877 | 107.0 |

| Doubling | Analysis ratio | Heap ratio |
| --- | ---: | ---: |
| 500 to 1000 | 1.11x | 1.11x |
| 1000 to 2000 | 1.51x | 1.24x |
| 2000 to 4000 | 1.53x | 1.37x |

Each doubling stays under 2.5x for both analysis time and retained heap. Fixed startup and loading costs make up
much of the smaller sizes, so their ratios are lower.

Leave out `--analysis-only` to also record clean, no-op and incremental build times.

## Bazel and dotnet build on 1,000 libraries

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
