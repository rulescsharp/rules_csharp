# Design: dotnet build conformance suite

## Goal

Measure how closely a Bazel build matches `dotnet build` on the same project, and publish the result instead of asserting it.

## Harness

`tests/conformance/templates.sh` runs each `dotnet new` template in its own scratch workspace that depends on this checkout.

1. `dotnet new` and `dotnet build --no-incremental -v:diag` run with the SDK of the toolchain, through `@rules_csharp//csharp:dotnet`. The diagnostic log holds the real csc command line.
2. `sync --from-csproj` writes the BUILD files, and the NuGet and protobuf module lines it prints go into MODULE.bazel, as a user would paste them. Projects with protobuf use the proto module of this checkout and prebuilt protoc. The BUILD files are not edited by hand.
3. `bazel build //...` builds the generated targets, and `bazel aquery 'mnemonic(CSharpCompile, //...)'` gives the CSharpCompile action.
4. `tests/conformance/compare.py` normalizes both command lines and diffs them.

Every step runs under a time limit, so a hang shows up as a failed row instead of a stuck job. Bazel runs with `--symlink_prefix=/`. The SDK 10 MSBuild that sync calls follows the `bazel-*` convenience symlinks into the output base and hangs.

The xunit, nunit and mstest projects get a name that differs from the template. A project named `xunit` references the `xunit` package, and restore fails with NU1108.

## Normalization

- Paths become file names, and `/` and `-` option prefixes are the same.
- Options that only name outputs, and flags that repeat csc defaults such as `/optimize-`, are dropped.
- Repeated `nowarn` values count once, and define, nowarn and interceptor lists compare as sets.
- The generated assembly info and target framework attribute sources compare under fixed names, because the two sides name them differently.
- A Bazel source directory, such as the output of the protobuf and gRPC generator, compares as the files in that directory, which is what the compile receives.

Everything else compares as written. A template passes the compiler check only when both builds succeed and the diff is empty.

## Output

The script writes a Markdown table with one row per template and the pass rates for `dotnet build`, for a Bazel build with no hand edits, and for matching compiler inputs. CI writes it to the job summary. `docs/conformance.md` is the checked-in copy. The job fails only when the harness itself cannot run, so the rates are reported rather than gated.

## Results today

All 15 templates build with `dotnet build` and with Bazel from the generated BUILD files. No template has identical compiler inputs yet. The common gaps are `warnaserror+:NU1605,SYSLIB0011`, interceptor namespaces, and ASP.NET Core, worker and test analyzers.

## Open-source repositories

`tests/conformance/corpus.sh` fetches five open-source repositories at the commits listed in the script and builds each project with `dotnet build` and with Bazel. It shares its setup with `templates.sh` and uses the same `compare.py`. The three eShop projects that use MAUI are excluded. Both builds use the .NET 11 SDK. Bazel builds with `--keep_going`, so one failing project does not hide the others. A separate CI job writes per-repository and per-project tables to its job summary.
