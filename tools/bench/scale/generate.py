#!/usr/bin/env python3
"""Generate deterministic layered C# Bazel workspaces for scale benchmarking."""

from __future__ import annotations

import argparse
from pathlib import Path

DEFAULT_LAYERS = 10
DEFAULT_DEPS_PER_LIB = 3
DEFAULT_TFM = "net10.0"


def repo_root() -> Path:
    return Path(__file__).resolve().parents[3]


def build_graph(
    libraries: int,
    layers: int = DEFAULT_LAYERS,
    deps_per_lib: int = DEFAULT_DEPS_PER_LIB,
) -> tuple[list[list[int]], dict[int, list[int]]]:
    """Build a deterministic layered DAG of library indices."""
    if libraries < 1:
        raise ValueError("libraries must be >= 1")
    if layers < 1:
        raise ValueError("layers must be >= 1")
    if deps_per_lib < 0:
        raise ValueError("deps_per_lib must be >= 0")

    effective_layers = min(layers, libraries)
    base, rem = divmod(libraries, effective_layers)
    layer_members: list[list[int]] = []
    idx = 0
    for layer_idx in range(effective_layers):
        count = base + (1 if layer_idx < rem else 0)
        layer_members.append(list(range(idx, idx + count)))
        idx += count

    deps: dict[int, list[int]] = {}
    for layer_idx, members in enumerate(layer_members):
        if layer_idx == 0 or deps_per_lib == 0:
            for lib_id in members:
                deps[lib_id] = []
            continue

        prev = layer_members[layer_idx - 1]
        prev_count = len(prev)
        for pos, lib_id in enumerate(members):
            chosen: list[int] = []
            seen: set[int] = set()

            # Take most direct dependencies from the previous layer and one
            # skip-layer dependency when depth >= 2 to create realistic fan-in.
            direct_from_prev = deps_per_lib - 1 if (layer_idx >= 2 and deps_per_lib >= 2) else deps_per_lib
            for j in range(min(direct_from_prev, prev_count)):
                cand = prev[(pos + j * 7 + layer_idx * 3) % prev_count]
                if cand not in seen:
                    seen.add(cand)
                    chosen.append(cand)

            if layer_idx >= 2 and deps_per_lib >= 2:
                earlier_layer = layer_members[(pos + layer_idx) % (layer_idx - 1)]
                cand = earlier_layer[(pos * 5 + layer_idx) % len(earlier_layer)]
                if cand not in seen:
                    seen.add(cand)
                    chosen.append(cand)

            # Fill any remaining slots from the previous layer if deduplication left room.
            step = 0
            while len(chosen) < min(deps_per_lib, prev_count) and step < prev_count:
                cand = prev[(pos + step) % prev_count]
                step += 1
                if cand not in seen:
                    seen.add(cand)
                    chosen.append(cand)

            chosen.sort()
            deps[lib_id] = chosen

    return layer_members, deps


def lib_package(layer_idx: int, lib_id: int) -> str:
    return f"l{layer_idx:02d}/lib{lib_id:04d}"


def lib_name(lib_id: int) -> str:
    return f"lib{lib_id:04d}"


def class_name(lib_id: int) -> str:
    return f"Lib{lib_id:04d}"


def write_dotnet_projects(
    out_dir: Path,
    layer_members: list[list[int]],
    deps: dict[int, list[int]],
    target_framework: str,
) -> None:
    """Write a csproj per library, Directory.Build.props and bench.slnx matching the Bazel targets."""
    lib_to_layer = {lib_id: idx for idx, members in enumerate(layer_members) for lib_id in members}
    projects: list[str] = []
    for lib_id in sorted(lib_to_layer):
        pkg = lib_package(lib_to_layer[lib_id], lib_id)
        name = lib_name(lib_id)
        lines = ['<Project Sdk="Microsoft.NET.Sdk">']
        if deps[lib_id]:
            lines.append("  <ItemGroup>")
            for d in deps[lib_id]:
                dep_pkg = lib_package(lib_to_layer[d], d)
                lines.append(f'    <ProjectReference Include="../../{dep_pkg}/{lib_name(d)}.csproj" />')
            lines.append("  </ItemGroup>")
        lines.append("</Project>")
        (out_dir / pkg / f"{name}.csproj").write_text("\n".join(lines) + "\n", encoding="utf-8")
        projects.append(f"{pkg}/{name}.csproj")

    (out_dir / "Directory.Build.props").write_text(
        "<Project>\n"
        "  <PropertyGroup>\n"
        f"    <TargetFramework>{target_framework}</TargetFramework>\n"
        "    <Nullable>enable</Nullable>\n"
        "    <ImplicitUsings>enable</ImplicitUsings>\n"
        "  </PropertyGroup>\n"
        "</Project>\n",
        encoding="utf-8",
    )
    entries = "".join(f'  <Project Path="{proj}" />\n' for proj in projects)
    (out_dir / "bench.slnx").write_text(f"<Solution>\n{entries}</Solution>\n", encoding="utf-8")


def generate_workspace(
    out_dir: Path,
    libraries: int,
    layers: int = DEFAULT_LAYERS,
    deps_per_lib: int = DEFAULT_DEPS_PER_LIB,
    rules_csharp_path: Path | None = None,
    target_framework: str = DEFAULT_TFM,
    dotnet: bool = False,
) -> dict[str, object]:
    """Write a complete standalone Bazel workspace of layered C# libraries."""
    rules_path = (rules_csharp_path or repo_root()).resolve()
    layer_members, deps = build_graph(libraries, layers, deps_per_lib)

    out_dir.mkdir(parents=True, exist_ok=True)

    bazelversion_src = rules_path / ".bazelversion"
    bazelversion = bazelversion_src.read_text(encoding="utf-8").strip() if bazelversion_src.is_file() else "9.4.0"
    (out_dir / ".bazelversion").write_text(f"{bazelversion}\n", encoding="utf-8")

    (out_dir / ".bazelrc").write_text(
        "build --incompatible_strict_action_env\n",
        encoding="utf-8",
    )

    rules_path_str = rules_path.as_posix()
    (out_dir / "MODULE.bazel").write_text(
        f'''module(
    name = "scale_bench",
    version = "0.0.0",
)

bazel_dep(name = "rules_csharp", version = "0.0.0")
local_path_override(
    module_name = "rules_csharp",
    path = "{rules_path_str}",
)

csharp = use_extension("@rules_csharp//csharp:extensions.bzl", "csharp")
use_repo(csharp, "dotnet_toolchains")
register_toolchains("@dotnet_toolchains//:all")
''',
        encoding="utf-8",
    )

    lib_to_layer: dict[int, int] = {}
    for layer_idx, members in enumerate(layer_members):
        for lib_id in members:
            lib_to_layer[lib_id] = layer_idx

    for layer_idx, members in enumerate(layer_members):
        for lib_id in members:
            pkg = lib_package(layer_idx, lib_id)
            pkg_dir = out_dir / pkg
            pkg_dir.mkdir(parents=True, exist_ok=True)

            name = lib_name(lib_id)
            cls = class_name(lib_id)
            dep_ids = deps[lib_id]

            dep_labels = [
                f"//{lib_package(lib_to_layer[d], d)}:{lib_name(d)}"
                for d in dep_ids
            ]

            deps_block = ""
            if dep_labels:
                joined = "\n".join(f'        "{lbl}",' for lbl in dep_labels)
                deps_block = f"    deps = [\n{joined}\n    ],\n"

            (pkg_dir / "BUILD.bazel").write_text(
                f'''load("@rules_csharp//csharp:defs.bzl", "csharp_library")

csharp_library(
    name = "{name}",
    srcs = [
        "Helper.cs",
        "{cls}.cs",
    ],
    target_framework = "{target_framework}",
    visibility = ["//visibility:public"],
{deps_block})
''',
                encoding="utf-8",
            )

            (pkg_dir / "Helper.cs").write_text(
                f'''namespace Scale.{cls};

public static class Helper
{{
    public static int Step(int x)
    {{
        return x + 1;
    }}
}}
''',
                encoding="utf-8",
            )

            calls = "".join(
                f"        acc += Scale.{class_name(d)}.{class_name(d)}.Compute(x);\n"
                for d in dep_ids
            )
            (pkg_dir / f"{cls}.cs").write_text(
                f'''namespace Scale.{cls};

public static class {cls}
{{
    public static int Compute(int x)
    {{
        int acc = Helper.Step(x);
{calls}        return acc;
    }}
}}
''',
                encoding="utf-8",
            )

    if dotnet:
        write_dotnet_projects(out_dir, layer_members, deps, target_framework)

    last_layer = len(layer_members) - 1
    last_id = layer_members[-1][-1]
    first_pkg = lib_package(0, 0)
    return {
        "out_dir": str(out_dir),
        "libraries": libraries,
        "layers": len(layer_members),
        "deps_per_lib": deps_per_lib,
        "target_framework": target_framework,
        "first_target": f"//{first_pkg}:{lib_name(0)}",
        "incremental_file": f"{first_pkg}/Helper.cs",
        "root_incremental_file": f"{lib_package(last_layer, last_id)}/Helper.cs",
    }


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Generate a layered C# Bazel workspace for scale benchmarking.",
    )
    parser.add_argument("--out", type=Path, required=True, help="Output workspace directory.")
    parser.add_argument("--libraries", type=int, default=500, help="Number of csharp_library targets.")
    parser.add_argument("--layers", type=int, default=DEFAULT_LAYERS, help="Number of dependency layers.")
    parser.add_argument("--deps-per-lib", type=int, default=DEFAULT_DEPS_PER_LIB, help="Direct dependencies per library.")
    parser.add_argument("--rules-csharp", type=Path, default=None, help="Path to rules_csharp checkout.")
    parser.add_argument("--target-framework", default=DEFAULT_TFM, help="Target framework moniker.")
    parser.add_argument(
        "--dotnet",
        action="store_true",
        help="Also write a csproj per library, Directory.Build.props and bench.slnx.",
    )
    args = parser.parse_args(argv)

    meta = generate_workspace(
        out_dir=args.out,
        libraries=args.libraries,
        layers=args.layers,
        deps_per_lib=args.deps_per_lib,
        rules_csharp_path=args.rules_csharp,
        target_framework=args.target_framework,
        dotnet=args.dotnet,
    )
    print(
        f"Generated {meta['libraries']} libraries across {meta['layers']} layers "
        f"(deps_per_lib={meta['deps_per_lib']}) in {meta['out_dir']}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
