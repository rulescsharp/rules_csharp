#!/usr/bin/env python3
"""Run scale benchmarks across layered C# workspaces and record metrics."""

from __future__ import annotations

import argparse
import gzip
import json
import os
import platform
import re
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

from generate import DEFAULT_DEPS_PER_LIB, DEFAULT_LAYERS, DEFAULT_TFM, generate_workspace, repo_root

DEFAULT_SIZES = (500, 1000, 2000, 4000)

_HEAP_RE = re.compile(r"^\s*([0-9]+(?:\.[0-9]+)?)\s*(B|KB|MB|GB)\s*$", re.IGNORECASE)
_HEAP_SCALE_MB = {
    "B": 1.0 / (1024 * 1024),
    "KB": 1.0 / 1024,
    "MB": 1.0,
    "GB": 1024.0,
}


def parse_heap_mb(text: str) -> float:
    """Parse 'bazel info used-heap-size-after-gc' output into megabytes."""
    for line in reversed(text.strip().splitlines()):
        m = _HEAP_RE.match(line)
        if m:
            value = float(m.group(1))
            unit = m.group(2).upper()
            return round(value * _HEAP_SCALE_MB[unit], 2)
    raise ValueError(f"Could not parse heap size from: {text!r}")


def parse_profile_analysis_s(profile_path: Path) -> float | None:
    """Extract load+analysis duration in seconds from a Bazel JSON profile."""
    with gzip.open(profile_path, "rt", encoding="utf-8") as f:
        data = json.load(f)
    events = data.get("traceEvents", [])
    markers = [
        (int(e["ts"]), str(e.get("name", "")))
        for e in events
        if e.get("cat") == "build phase marker" and "ts" in e
    ]
    markers.sort(key=lambda item: item[0])

    start_ts: int | None = None
    for ts, name in markers:
        if name == "Load and analyze dependencies":
            start_ts = ts
            continue
        if start_ts is not None:
            return round((ts - start_ts) / 1_000_000.0, 3)
    return None


def compute_doubling_ratios(results: list[dict[str, object]]) -> list[dict[str, object]]:
    """Compute analysis time and heap ratios for consecutive 2x size pairs."""
    by_size = {int(r["libraries"]): r for r in results}
    ratios: list[dict[str, object]] = []
    for size in sorted(by_size):
        doubled = size * 2
        if doubled not in by_size:
            continue
        a = by_size[size]
        b = by_size[doubled]
        a_time = float(a["analysis_s"])
        b_time = float(b["analysis_s"])
        a_heap = float(a["retained_heap_mb"])
        b_heap = float(b["retained_heap_mb"])
        ratios.append({
            "from": size,
            "to": doubled,
            "analysis_ratio": round(b_time / a_time, 2) if a_time > 0 else None,
            "heap_ratio": round(b_heap / a_heap, 2) if a_heap > 0 else None,
        })
    return ratios


def format_summary_table(results: list[dict[str, object]], ratios: list[dict[str, object]]) -> str:
    """Format benchmark results and doubling ratios as a markdown table."""
    def fmt(val: object, suffix: str = "") -> str:
        if val is None:
            return "-"
        return f"{val}{suffix}"

    lines = [
        "| Libraries | Analysis (s) | Analysis Wall (s) | Retained Heap (MB) | Clean Build (s) | No-op Build (s) | Incremental (s) |",
        "| --- | ---: | ---: | ---: | ---: | ---: | ---: |",
    ]
    for r in results:
        lines.append(
            f"| {r['libraries']} "
            f"| {fmt(r['analysis_s'])} "
            f"| {fmt(r['analysis_wall_s'])} "
            f"| {fmt(r['retained_heap_mb'])} "
            f"| {fmt(r['clean_build_s'])} "
            f"| {fmt(r['noop_build_s'])} "
            f"| {fmt(r['incremental_build_s'])} |"
        )

    if ratios:
        lines.append("")
        lines.append("| Doubling | Analysis Ratio | Heap Ratio |")
        lines.append("| --- | ---: | ---: |")
        for pair in ratios:
            lines.append(
                f"| {pair['from']} -> {pair['to']} "
                f"| {fmt(pair['analysis_ratio'], 'x')} "
                f"| {fmt(pair['heap_ratio'], 'x')} |"
            )
    return "\n".join(lines)


def find_regressions(
    results: list[dict[str, object]], baseline: dict[str, object], max_regression: float
) -> list[str]:
    """List analysis time and heap values that grew more than max_regression over a baseline report."""
    base = {int(r["libraries"]): r for r in baseline["results"]}
    matched = [r for r in results if int(r["libraries"]) in base]
    if not matched:
        raise ValueError("Baseline has none of the measured sizes")
    found: list[str] = []
    for r in matched:
        b = base[int(r["libraries"])]
        for key in ("analysis_s", "retained_heap_mb"):
            limit = round(float(b[key]) * (1 + max_regression), 3)
            if float(r[key]) > limit:
                found.append(f"{r['libraries']} libraries: {key} is {r[key]}, baseline {b[key]}, limit {limit}")
    return found


def _clean_env() -> dict[str, str]:
    env = dict(os.environ)
    env.pop("GH_TOKEN", None)
    return env


def _run_cmd(cmd: list[str], cwd: Path, env: dict[str, str]) -> subprocess.CompletedProcess[str]:
    proc = subprocess.run(
        cmd,
        cwd=cwd,
        env=env,
        text=True,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
    )
    if proc.returncode != 0:
        raise RuntimeError(
            f"Command failed (exit {proc.returncode}): {' '.join(cmd)}\n"
            f"STDOUT:\n{proc.stdout[-2000:]}\nSTDERR:\n{proc.stderr[-2000:]}"
        )
    return proc


def _timed_cmd(cmd: list[str], cwd: Path, env: dict[str, str]) -> tuple[float, subprocess.CompletedProcess[str]]:
    t0 = time.monotonic()
    proc = _run_cmd(cmd, cwd, env)
    return round(time.monotonic() - t0, 3), proc


def _git_head(repo: Path) -> str:
    try:
        proc = subprocess.run(
            ["git", "rev-parse", "--short", "HEAD"],
            cwd=repo,
            text=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            check=True,
        )
        return proc.stdout.strip()
    except (OSError, subprocess.CalledProcessError):
        return "unknown"


def _bazel_version(bazel: str, cwd: Path, env: dict[str, str]) -> str:
    proc = _run_cmd([bazel, "--version"], cwd, env)
    return proc.stdout.strip()


def benchmark_size(
    size: int,
    work_dir: Path,
    repo_cache: Path,
    rules_path: Path,
    bazel: str,
    layers: int,
    deps_per_lib: int,
    target_framework: str,
    run_builds: bool,
    keep: bool,
) -> dict[str, object]:
    ws_dir = work_dir / f"ws_{size}"
    out_base = work_dir / f"out_{size}"
    profile_path = work_dir / f"profile_{size}.json.gz"
    env = _clean_env()

    if ws_dir.exists():
        shutil.rmtree(ws_dir)
    if out_base.exists():
        shutil.rmtree(out_base)

    meta = generate_workspace(
        out_dir=ws_dir,
        libraries=size,
        layers=layers,
        deps_per_lib=deps_per_lib,
        rules_csharp_path=rules_path,
        target_framework=target_framework,
    )

    base_cmd = [bazel, f"--output_base={out_base}"]
    common_flags = [f"--repository_cache={repo_cache}", "--disk_cache="]

    try:
        # Warm external repository fetches before timing cold analysis.
        _run_cmd(base_cmd + ["build", "--nobuild", *common_flags, str(meta["first_target"])], ws_dir, env)
        _run_cmd(base_cmd + ["shutdown"], ws_dir, env)

        analysis_wall_s, _ = _timed_cmd(
            base_cmd + ["build", "--nobuild", f"--profile={profile_path}", *common_flags, "//..."],
            ws_dir,
            env,
        )
        profile_s = parse_profile_analysis_s(profile_path)
        analysis_s = profile_s if profile_s is not None else analysis_wall_s

        heap_proc = _run_cmd(base_cmd + ["info", "used-heap-size-after-gc"], ws_dir, env)
        retained_heap_mb = parse_heap_mb(heap_proc.stdout)

        clean_build_s: float | None = None
        noop_build_s: float | None = None
        incremental_build_s: float | None = None

        if run_builds:
            _run_cmd(base_cmd + ["clean"], ws_dir, env)
            clean_build_s, _ = _timed_cmd(base_cmd + ["build", *common_flags, "//..."], ws_dir, env)
            noop_build_s, _ = _timed_cmd(base_cmd + ["build", *common_flags, "//..."], ws_dir, env)

            inc_file = ws_dir / str(meta["incremental_file"])
            original = inc_file.read_text(encoding="utf-8")
            updated = original.replace("return x + 1;", "return x + 2;", 1)
            if updated == original:
                raise RuntimeError(f"Expected body line not found in {inc_file}")
            inc_file.write_text(updated, encoding="utf-8")

            incremental_build_s, _ = _timed_cmd(base_cmd + ["build", *common_flags, "//..."], ws_dir, env)

        return {
            "libraries": size,
            "layers": meta["layers"],
            "deps_per_lib": deps_per_lib,
            "analysis_s": analysis_s,
            "analysis_wall_s": analysis_wall_s,
            "retained_heap_mb": retained_heap_mb,
            "clean_build_s": clean_build_s,
            "noop_build_s": noop_build_s,
            "incremental_build_s": incremental_build_s,
        }
    finally:
        subprocess.run(
            base_cmd + ["shutdown"],
            cwd=ws_dir if ws_dir.exists() else None,
            env=env,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        if not keep:
            shutil.rmtree(out_base, ignore_errors=True)
            shutil.rmtree(ws_dir, ignore_errors=True)
            profile_path.unlink(missing_ok=True)


def parse_sizes(raw: str) -> list[int]:
    sizes = [int(part.strip()) for part in raw.split(",") if part.strip()]
    if not sizes or any(s < 1 for s in sizes):
        raise ValueError(f"Invalid --sizes value: {raw!r}")
    return sizes


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Run rules_csharp scale benchmarks and record metrics.",
    )
    parser.add_argument(
        "--sizes",
        default=",".join(str(s) for s in DEFAULT_SIZES),
        help="Comma-separated library counts (default: 500,1000,2000,4000).",
    )
    parser.add_argument("--layers", type=int, default=DEFAULT_LAYERS, help="Dependency layers per workspace.")
    parser.add_argument("--deps-per-lib", type=int, default=DEFAULT_DEPS_PER_LIB, help="Direct dependencies per library.")
    parser.add_argument("--target-framework", default=DEFAULT_TFM, help="Target framework moniker.")
    parser.add_argument("--analysis-only", action="store_true", help="Record only analysis time and retained heap.")
    parser.add_argument(
        "--build-max-size",
        type=int,
        default=None,
        help="Run clean/no-op/incremental builds only for sizes <= this value.",
    )
    parser.add_argument("--json", dest="json_out", type=str, default=None, help="Write JSON report to path (or '-' for stdout).")
    parser.add_argument("--repo-cache", type=Path, default=None, help="Shared Bazel --repository_cache directory.")
    parser.add_argument("--work-dir", type=Path, default=None, help="Working directory for temporary workspaces.")
    parser.add_argument("--rules-csharp", type=Path, default=None, help="Path to rules_csharp checkout.")
    parser.add_argument("--bazel", default="bazel", help="Bazel executable.")
    parser.add_argument("--runs", type=int, default=1, help="Measure each size this many times and keep the best values.")
    parser.add_argument("--baseline", type=Path, default=None, help="JSON report to compare against. Exits 1 on a regression.")
    parser.add_argument(
        "--max-regression",
        type=float,
        default=0.25,
        help="Allowed growth over --baseline for analysis time and retained heap (default: 0.25).",
    )
    parser.add_argument("--keep", action="store_true", help="Keep generated workspaces and output bases.")
    args = parser.parse_args(argv)

    sizes = parse_sizes(args.sizes)
    if args.runs < 1:
        parser.error("--runs must be at least 1")
    rules_path = (args.rules_csharp or repo_root()).resolve()

    temp_root: Path | None = None
    if args.work_dir is None:
        temp_root = Path(tempfile.mkdtemp(prefix="rules_csharp_scale_"))
        work_dir = temp_root
    else:
        work_dir = args.work_dir.resolve()
        work_dir.mkdir(parents=True, exist_ok=True)

    repo_cache = (args.repo_cache.resolve() if args.repo_cache else work_dir / "repo_cache")
    repo_cache.mkdir(parents=True, exist_ok=True)

    env = _clean_env()
    bazel_ver = _bazel_version(args.bazel, rules_path, env)

    results: list[dict[str, object]] = []
    try:
        for size in sizes:
            run_builds = not args.analysis_only and (args.build_max_size is None or size <= args.build_max_size)
            print(f"Benchmarking {size} libraries (builds={'on' if run_builds else 'off'})...", file=sys.stderr, flush=True)
            rows = [
                benchmark_size(
                    size=size,
                    work_dir=work_dir,
                    repo_cache=repo_cache,
                    rules_path=rules_path,
                    bazel=args.bazel,
                    layers=args.layers,
                    deps_per_lib=args.deps_per_lib,
                    target_framework=args.target_framework,
                    run_builds=run_builds,
                    keep=args.keep,
                )
                for _ in range(args.runs)
            ]
            # Shared runners are noisy, so keep the fastest analysis and the smallest heap.
            row = min(rows, key=lambda r: float(r["analysis_s"]))
            row["retained_heap_mb"] = min(float(r["retained_heap_mb"]) for r in rows)
            results.append(row)
            print(
                f"  done: analysis={row['analysis_s']}s heap={row['retained_heap_mb']}MB "
                f"clean={row['clean_build_s']}s noop={row['noop_build_s']}s inc={row['incremental_build_s']}s",
                file=sys.stderr,
                flush=True,
            )
    finally:
        if temp_root is not None and not args.keep:
            shutil.rmtree(temp_root, ignore_errors=True)

    ratios = compute_doubling_ratios(results)
    report = {
        "commit": _git_head(rules_path),
        "bazel_version": bazel_ver,
        "host": {
            "system": platform.system(),
            "machine": platform.machine(),
            "cpus": os.cpu_count(),
        },
        "results": results,
        "doubling_ratios": ratios,
    }

    if args.json_out == "-":
        print(json.dumps(report, indent=2))
    else:
        print(format_summary_table(results, ratios))
        if args.json_out:
            out_path = Path(args.json_out)
            out_path.parent.mkdir(parents=True, exist_ok=True)
            out_path.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")

    if args.baseline:
        baseline = json.loads(args.baseline.read_text(encoding="utf-8"))
        regressions = find_regressions(results, baseline, args.max_regression)
        for line in regressions:
            print(f"Regression: {line}", file=sys.stderr)
        if regressions:
            return 1

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
