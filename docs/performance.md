# Analysis scaling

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
