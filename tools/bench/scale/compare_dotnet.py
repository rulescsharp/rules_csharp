#!/usr/bin/env python3
"""Compare Bazel and dotnet build times on a generated layered C# workspace."""

from __future__ import annotations

import argparse
import json
import os
import platform
import shutil
import statistics
import subprocess
import sys
import tempfile
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from generate import DEFAULT_DEPS_PER_LIB, DEFAULT_LAYERS, DEFAULT_TFM, generate_workspace, repo_root
from run import _bazel_version, _clean_env, _git_head, _run_cmd

CASES = ("clean", "noop", "leaf", "root")
CASE_LABELS = {
    "clean": "Clean",
    "noop": "No-op",
    "leaf": "Incremental, leaf library edited",
    "root": "Incremental, root library edited",
}


def find_dotnet(explicit: str | None, ws: Path, bazel: str, work_dir: Path, env: dict[str, str]) -> str:
    """Return a dotnet executable, falling back to the SDK of the workspace's C# toolchain."""
    if explicit:
        return explicit
    found = shutil.which("dotnet")
    if found:
        return found

    # bazel run writes a launcher that changes into the directory it was created from, so resolve
    # the SDK muxer from its runfiles and call that directly.
    launcher = work_dir / "dotnet_launcher"
    _run_cmd([bazel, "run", "@rules_csharp//csharp:dotnet", f"--script_path={launcher}"], ws, env)
    inner = None
    for line in launcher.read_text(encoding="utf-8").splitlines():
        parts = line.strip().split()
        if parts and parts[0].startswith("/") and parts[0].endswith("/dotnet"):
            inner = Path(parts[0])
    if inner is None:
        raise RuntimeError(f"Could not find the dotnet launcher in {launcher}")
    muxers = sorted(Path(f"{inner}.runfiles").glob("*/dotnet"))
    if not muxers:
        raise RuntimeError(f"Could not find the SDK muxer next to {inner}")
    muxer = muxers[0].resolve()

    wrapper = work_dir / "dotnet"
    wrapper.write_text(
        "#!/usr/bin/env bash\n"
        f'export DOTNET_ROOT="{muxer.parent}"\n'
        "export DOTNET_MULTILEVEL_LOOKUP=0 DOTNET_CLI_TELEMETRY_OPTOUT=1 DOTNET_NOLOGO=1 DOTNET_SKIP_FIRST_TIME_EXPERIENCE=1\n"
        f'exec "{muxer}" "$@"\n',
        encoding="utf-8",
    )
    wrapper.chmod(0o755)
    return str(wrapper)


def toggle_body(path: Path) -> None:
    """Flip the method body in a generated Helper.cs between two equivalent forms."""
    text = path.read_text(encoding="utf-8")
    if "return x + 1;" in text:
        updated = text.replace("return x + 1;", "return x + 2;", 1)
    elif "return x + 2;" in text:
        updated = text.replace("return x + 2;", "return x + 1;", 1)
    else:
        raise RuntimeError(f"Expected body line not found in {path}")
    path.write_text(updated, encoding="utf-8")


def timed(cmd: list[str], cwd: Path, env: dict[str, str]) -> tuple[float, str]:
    start = time.monotonic()
    proc = _run_cmd(cmd, cwd, env)
    return round(time.monotonic() - start, 3), proc.stdout + proc.stderr


def median(values: list[float]) -> float:
    return round(statistics.median(values), 2)


def remove_dotnet_outputs(ws: Path) -> None:
    for pattern in ("l*/lib*/bin", "l*/lib*/obj"):
        for path in ws.glob(pattern):
            shutil.rmtree(path, ignore_errors=True)


def count_dotnet_assemblies(ws: Path) -> int:
    return sum(1 for p in ws.glob("l*/lib*/bin/*/*/lib*.dll") if p.stem == p.parents[3].name)


class BazelSide:
    name = "bazel"

    def __init__(self, ws: Path, out_base: Path, repo_cache: Path, bazel: str, env: dict[str, str]) -> None:
        self.ws = ws
        self.out_base = out_base
        self.env = env
        self.base = [bazel, f"--output_base={out_base}"]
        self.flags = [f"--repository_cache={repo_cache}", "--disk_cache="]

    def shutdown(self) -> None:
        subprocess.run(self.base + ["shutdown"], cwd=self.ws, env=self.env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    def build(self) -> tuple[float, str]:
        return timed(self.base + ["build", *self.flags, "//..."], self.ws, self.env)

    def prepare_clean(self) -> None:
        self.shutdown()
        shutil.rmtree(self.out_base, ignore_errors=True)

    def warm(self) -> None:
        self.prepare_clean()
        _run_cmd(self.base + ["build", "--nobuild", *self.flags, "//..."], self.ws, self.env)

    def check(self, libraries: int) -> None:
        pass


class DotnetSide:
    name = "dotnet"

    def __init__(self, ws: Path, dotnet: str, env: dict[str, str]) -> None:
        self.ws = ws
        self.dotnet = dotnet
        self.env = env

    def shutdown(self) -> None:
        subprocess.run([self.dotnet, "build-server", "shutdown"], cwd=self.ws, env=self.env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    def build(self) -> tuple[float, str]:
        return timed([self.dotnet, "build", "bench.slnx", "--no-restore"], self.ws, self.env)

    def prepare_clean(self) -> None:
        self.shutdown()
        remove_dotnet_outputs(self.ws)
        _run_cmd([self.dotnet, "restore", "bench.slnx"], self.ws, self.env)
        self.shutdown()

    def warm(self) -> None:
        pass

    def check(self, libraries: int) -> None:
        built = count_dotnet_assemblies(self.ws)
        if built != libraries:
            raise RuntimeError(f"dotnet build produced {built} assemblies, expected {libraries}")


def measure_run(side: BazelSide | DotnetSide, leaf: Path, root: Path, libraries: int) -> dict[str, float]:
    result: dict[str, float] = {}
    side.prepare_clean()
    result["clean"], _ = side.build()
    side.check(libraries)
    result["noop"], _ = side.build()
    toggle_body(leaf)
    result["leaf"], _ = side.build()
    toggle_body(root)
    result["root"], _ = side.build()
    return result


def format_table(summary: dict[str, dict[str, float]]) -> str:
    lines = ["| Build | dotnet build | Bazel |", "| --- | ---: | ---: |"]
    for case in CASES:
        lines.append(f"| {CASE_LABELS[case]} | {summary['dotnet'][case]:.2f} s | {summary['bazel'][case]:.2f} s |")
    return "\n".join(lines)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Compare Bazel and dotnet build times on a generated workspace.")
    parser.add_argument("--libraries", type=int, default=1000, help="Number of libraries (default: 1000).")
    parser.add_argument("--layers", type=int, default=DEFAULT_LAYERS, help="Dependency layers.")
    parser.add_argument("--deps-per-lib", type=int, default=DEFAULT_DEPS_PER_LIB, help="Direct dependencies per library.")
    parser.add_argument("--target-framework", default=DEFAULT_TFM, help="Target framework moniker.")
    parser.add_argument("--runs", type=int, default=3, help="Measured runs per side (default: 3).")
    parser.add_argument("--work-dir", type=Path, default=None, help="Working directory for the workspace and output base.")
    parser.add_argument("--repo-cache", type=Path, default=None, help="Bazel --repository_cache directory.")
    parser.add_argument("--rules-csharp", type=Path, default=None, help="Path to rules_csharp checkout.")
    parser.add_argument("--bazel", default="bazel", help="Bazel executable.")
    parser.add_argument("--dotnet", default=None, help="dotnet executable (default: dotnet on PATH, else the toolchain SDK).")
    parser.add_argument("--json", dest="json_out", type=Path, default=None, help="Write a JSON report to this path.")
    parser.add_argument("--keep", action="store_true", help="Keep the generated workspace and output base.")
    args = parser.parse_args(argv)

    if args.runs < 1:
        raise SystemExit("--runs must be >= 1")

    rules_path = (args.rules_csharp or repo_root()).resolve()
    temp_root: Path | None = None
    if args.work_dir is None:
        temp_root = Path(tempfile.mkdtemp(prefix="rules_csharp_compare_"))
        work_dir = temp_root
    else:
        work_dir = args.work_dir.resolve()
        work_dir.mkdir(parents=True, exist_ok=True)
    repo_cache = args.repo_cache.resolve() if args.repo_cache else work_dir / "repo_cache"
    repo_cache.mkdir(parents=True, exist_ok=True)

    env = _clean_env()
    ws = work_dir / "ws"
    out_base = work_dir / "out"
    if ws.exists():
        shutil.rmtree(ws)
    meta = generate_workspace(
        out_dir=ws,
        libraries=args.libraries,
        layers=args.layers,
        deps_per_lib=args.deps_per_lib,
        rules_csharp_path=rules_path,
        target_framework=args.target_framework,
        dotnet=True,
    )
    leaf = ws / str(meta["incremental_file"])
    root = ws / str(meta["root_incremental_file"])

    bazel_side = BazelSide(ws, out_base, repo_cache, args.bazel, env)
    dotnet = find_dotnet(args.dotnet, ws, args.bazel, work_dir, env)
    dotnet_side = DotnetSide(ws, dotnet, env)
    sides = [dotnet_side, bazel_side]

    samples: dict[str, dict[str, list[float]]] = {s.name: {c: [] for c in CASES} for s in sides}
    try:
        # Warm the repository cache and the SDK before any timed run.
        for side in sides:
            side.warm()
        for side in sides:
            side.prepare_clean()
            side.build()

        for run_idx in range(args.runs):
            for side in sides:
                print(f"Run {run_idx + 1}/{args.runs}: {side.name}...", file=sys.stderr, flush=True)
                result = measure_run(side, leaf, root, args.libraries)
                for case in CASES:
                    samples[side.name][case].append(result[case])
                print("  " + " ".join(f"{c}={result[c]}s" for c in CASES), file=sys.stderr, flush=True)
    finally:
        bazel_side.shutdown()
        dotnet_side.shutdown()
        if not args.keep:
            shutil.rmtree(out_base, ignore_errors=True)
            shutil.rmtree(ws, ignore_errors=True)
            if temp_root is not None:
                shutil.rmtree(temp_root, ignore_errors=True)

    summary = {name: {c: median(vals) for c, vals in cases.items()} for name, cases in samples.items()}
    sdk = _run_cmd([dotnet, "--version"], rules_path, env).stdout.strip()
    report = {
        "commit": _git_head(rules_path),
        "bazel_version": _bazel_version(args.bazel, rules_path, env),
        "dotnet_sdk": sdk,
        "libraries": args.libraries,
        "layers": meta["layers"],
        "deps_per_lib": args.deps_per_lib,
        "target_framework": args.target_framework,
        "runs": args.runs,
        "leaf_file": meta["incremental_file"],
        "root_file": meta["root_incremental_file"],
        "host": {
            "system": platform.system(),
            "machine": platform.machine(),
            "cpus": os.cpu_count(),
        },
        "samples": samples,
        "median": summary,
    }

    print(
        f"{args.libraries} libraries, {meta['layers']} layers, {args.deps_per_lib} deps per library, "
        f"{args.target_framework}, median of {args.runs} runs, {report['bazel_version']}, "
        f".NET SDK {sdk}, {platform.system()} {platform.machine()}, {os.cpu_count()} cores"
    )
    print()
    print(format_table(summary))
    if args.json_out:
        args.json_out.parent.mkdir(parents=True, exist_ok=True)
        args.json_out.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
