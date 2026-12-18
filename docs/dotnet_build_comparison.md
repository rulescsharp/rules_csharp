# Bazel and dotnet build on a generated solution

`tools/bench/compare_dotnet_build.sh` writes a solution of N libraries in a chain, an app that references
every library and a test that references the last one, each with a csproj and a BUILD file over the same
sources, all targeting net10.0. Both sides use the toolchain's SDK through `bazel run @rules_csharp//csharp:dotnet`.
Each cell is the median of R runs.

- Cold: `bazel clean` and `bazel shutdown` with fetched repos kept, and `dotnet build-server shutdown` with
  every bin and obj removed. Restore runs before the dotnet build and is not timed.
- Warm: the build right after a finished build, with nothing changed, with a method body edited in lib1, the
  deepest library, or with a public type added to lib1.
- Cold with a warm disk cache: `bazel clean` and `bazel shutdown`, then a build with a `--disk_cache` that an
  earlier build filled.

Measured on Dec 10 2026 with N = 20 and R = 5:

```
tools/bench/compare_dotnet_build.sh -n 20 -r 5
```

20 libraries, 5 runs, bazel 9.3.1, .NET SDK 10.0.116, Linux x86_64, 8 cores

| Build | dotnet build | Bazel |
| --- | --- | --- |
| Cold | 5.82 s | 8.17 s |
| Warm, nothing changed | 1.85 s | 0.22 s |
| Warm, method body edited in lib1 | 1.47 s | 0.38 s |
| Warm, public signature added in lib1 | 2.26 s | 1.81 s |
| Cold with a warm disk cache | | 5.12 s |

With `-c URL`, the cached cold build reads from `--remote_cache=URL` (instance `main`) instead of a local
`--disk_cache` and fails unless every non-internal spawn is a remote cache hit. With `-t MAX_RATIO`, the
script fails if the cached cold median divided by the `dotnet build` cold median exceeds `MAX_RATIO`.
CI runs `tools/bench/compare_dotnet_build.sh -n 30 -r 3 -c grpc://127.0.0.1:50051 -t 1.00` against a local
NativeLink cache, gating on a remote-cache cold build no slower than `dotnet build` (1.00x).
