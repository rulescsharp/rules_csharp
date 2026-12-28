#!/usr/bin/env python3
"""Unit tests for tools/bench/scale generator and benchmark runner."""

from __future__ import annotations

import gzip
import json
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import generate
import run


class GenerateTests(unittest.TestCase):
    def test_graph_is_acyclic_layered_and_deterministic(self) -> None:
        layers_a, deps_a = generate.build_graph(libraries=60, layers=6, deps_per_lib=3)
        layers_b, deps_b = generate.build_graph(libraries=60, layers=6, deps_per_lib=3)
        self.assertEqual(layers_a, layers_b)
        self.assertEqual(deps_a, deps_b)
        self.assertEqual(len(layers_a), 6)
        self.assertEqual(sum(len(m) for m in layers_a), 60)

        lib_layer = {lib_id: idx for idx, members in enumerate(layers_a) for lib_id in members}
        for lib_id, dep_ids in deps_a.items():
            layer = lib_layer[lib_id]
            if layer == 0:
                self.assertEqual(dep_ids, [])
            else:
                self.assertGreater(len(dep_ids), 0)
                self.assertLessEqual(len(dep_ids), 3)
                self.assertEqual(len(dep_ids), len(set(dep_ids)))
                for d in dep_ids:
                    self.assertLess(lib_layer[d], layer)

    def test_generate_workspace_writes_expected_files(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp) / "ws"
            meta = generate.generate_workspace(
                out_dir=out,
                libraries=12,
                layers=4,
                deps_per_lib=2,
                target_framework="net10.0",
            )
            self.assertEqual(meta["libraries"], 12)
            self.assertEqual(meta["layers"], 4)
            self.assertTrue((out / "MODULE.bazel").is_file())
            self.assertTrue((out / ".bazelversion").is_file())
            self.assertTrue((out / ".bazelrc").is_file())
            self.assertTrue((out / str(meta["incremental_file"])).is_file())

            build_files = sorted(out.glob("l*/lib*/BUILD.bazel"))
            self.assertEqual(len(build_files), 12)
            cs_files = sorted(out.glob("l*/lib*/*.cs"))
            self.assertEqual(len(cs_files), 24)

            # A top-layer library should reference at least one dependency in BUILD.bazel and .cs.
            last_build = build_files[-1].read_text(encoding="utf-8")
            self.assertIn('load("@rules_csharp//csharp:defs.bzl", "csharp_library")', last_build)
            self.assertIn("deps = [", last_build)
            last_cs = (build_files[-1].parent / "Lib0011.cs").read_text(encoding="utf-8")
            self.assertIn("Scale.Lib", last_cs)

    def test_dotnet_projects_match_bazel_deps(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            plain = Path(tmp) / "plain"
            generate.generate_workspace(out_dir=plain, libraries=12, layers=4, deps_per_lib=2)
            self.assertFalse((plain / "bench.slnx").exists())
            self.assertEqual(list(plain.glob("l*/lib*/*.csproj")), [])

            out = Path(tmp) / "ws"
            meta = generate.generate_workspace(
                out_dir=out,
                libraries=12,
                layers=4,
                deps_per_lib=2,
                target_framework="net9.0",
                dotnet=True,
            )
            self.assertTrue((out / str(meta["root_incremental_file"])).is_file())
            self.assertEqual(meta["root_incremental_file"], "l03/lib0011/Helper.cs")
            self.assertIn("<TargetFramework>net9.0</TargetFramework>", (out / "Directory.Build.props").read_text(encoding="utf-8"))

            slnx = (out / "bench.slnx").read_text(encoding="utf-8")
            self.assertEqual(slnx.count("<Project Path="), 12)

            build_files = sorted(out.glob("l*/lib*/BUILD.bazel"))
            self.assertEqual(len(list(out.glob("l*/lib*/*.csproj"))), 12)
            for build in build_files:
                pkg_dir = build.parent
                csproj = (pkg_dir / f"{pkg_dir.name}.csproj").read_text(encoding="utf-8")
                bazel_deps = sorted(
                    line.strip().strip('",').split(":")[0].removeprefix("//")
                    for line in build.read_text(encoding="utf-8").splitlines()
                    if line.strip().startswith('"//')
                )
                csproj_deps = sorted(
                    line.split('Include="../../')[1].split('"')[0].rsplit("/", 1)[0]
                    for line in csproj.splitlines()
                    if "<ProjectReference" in line
                )
                self.assertEqual(csproj_deps, bazel_deps, pkg_dir.name)
                self.assertIn(f'<Project Path="{pkg_dir.parent.name}/{pkg_dir.name}/{pkg_dir.name}.csproj" />', slnx)

    def test_validation_rejects_invalid_args(self) -> None:
        with self.assertRaises(ValueError):
            generate.build_graph(libraries=0)
        with self.assertRaises(ValueError):
            generate.build_graph(libraries=10, layers=0)
        with self.assertRaises(ValueError):
            generate.build_graph(libraries=10, deps_per_lib=-1)


class RunHelperTests(unittest.TestCase):
    def test_parse_heap_mb(self) -> None:
        self.assertEqual(run.parse_heap_mb("412MB\n"), 412.0)
        self.assertEqual(run.parse_heap_mb("WARNING: foo\n1.5GB\n"), 1536.0)
        self.assertEqual(run.parse_heap_mb("512KB"), 0.5)
        with self.assertRaises(ValueError):
            run.parse_heap_mb("not a size")

    def test_parse_profile_analysis_s(self) -> None:
        profile = {
            "traceEvents": [
                {"cat": "build phase marker", "name": "Initialize command", "ts": 0},
                {"cat": "build phase marker", "name": "Load and analyze dependencies", "ts": 1_000_000},
                {"cat": "build phase marker", "name": "Complete build", "ts": 3_250_000},
            ]
        }
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "p.json.gz"
            with gzip.open(path, "wt", encoding="utf-8") as f:
                json.dump(profile, f)
            self.assertEqual(run.parse_profile_analysis_s(path), 2.25)

    def test_doubling_ratios_and_table(self) -> None:
        rows = [
            {
                "libraries": 500,
                "analysis_s": 2.0,
                "analysis_wall_s": 2.5,
                "retained_heap_mb": 100.0,
                "clean_build_s": 10.0,
                "noop_build_s": 0.5,
                "incremental_build_s": 1.2,
            },
            {
                "libraries": 1000,
                "analysis_s": 4.4,
                "analysis_wall_s": 5.0,
                "retained_heap_mb": 210.0,
                "clean_build_s": None,
                "noop_build_s": None,
                "incremental_build_s": None,
            },
        ]
        ratios = run.compute_doubling_ratios(rows)
        self.assertEqual(ratios, [{"from": 500, "to": 1000, "analysis_ratio": 2.2, "heap_ratio": 2.1}])
        table = run.format_summary_table(rows, ratios)
        self.assertIn("| 500 | 2.0 | 2.5 | 100.0 | 10.0 | 0.5 | 1.2 |", table)
        self.assertIn("| 1000 | 4.4 | 5.0 | 210.0 | - | - | - |", table)
        self.assertIn("| 500 -> 1000 | 2.2x | 2.1x |", table)

    def test_find_regressions(self) -> None:
        baseline = {"results": [{"libraries": 2000, "analysis_s": 4.0, "retained_heap_mb": 80.0}]}
        ok = [{"libraries": 2000, "analysis_s": 5.0, "retained_heap_mb": 100.0}]
        self.assertEqual(run.find_regressions(ok, baseline, 0.25), [])
        slow = [{"libraries": 2000, "analysis_s": 5.1, "retained_heap_mb": 100.1}]
        found = run.find_regressions(slow, baseline, 0.25)
        self.assertEqual(len(found), 2)
        self.assertIn("analysis_s is 5.1, baseline 4.0, limit 5.0", found[0])
        with self.assertRaises(ValueError):
            run.find_regressions([{"libraries": 500, "analysis_s": 1.0, "retained_heap_mb": 1.0}], baseline, 0.25)


if __name__ == "__main__":
    unittest.main()
