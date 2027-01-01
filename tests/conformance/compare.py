#!/usr/bin/env python3
"""Compare the csc command line dotnet build ran with the CSharpCompile action Bazel ran.

Usage: compare.py <diag log of dotnet build -v:diag> <bazel aquery output> <diff file> [bazel execution root]
Prints "match", "differ" or "missing" and writes the differences to the diff file.
"""
import collections
import os
import re
import shlex
import sys

# Options that only name outputs or repeat csc defaults, so they say nothing about the inputs.
IGNORED = {"out", "pdb", "refout", "doc", "errorreport", "fullpaths", "nologo", "utf8output",
           "filealign", "noconfig", "deterministic"}
DEFAULTS = {"checked-", "unsafe-", "optimize-", "warnaserror-", "debug+"}
FILE_OPTS = {"reference", "analyzer", "analyzerconfig", "additionalfile", "resource",
             "linkresource", "ruleset", "keyfile", "embed"}
LIST_OPTS = {"define", "nowarn", "warnaserror"}


def dotnet_args(path):
    with open(path, encoding="utf-8", errors="replace") as f:
        for line in f:
            if re.search(r"[/\\]csc(\.dll)? ", line) and "PathToTool" not in line:
                line = re.sub(r"\s*\(TaskId:\d+\)\s*$", "", line.strip())
                toks = shlex.split(line, posix=False)
                i = next(k for k, t in enumerate(toks) if re.search(r"[/\\]csc(\.dll)?$", t))
                return [t.strip('"') for t in toks[i + 1:]]
    return None


def bazel_actions(path):
    with open(path, encoding="utf-8", errors="replace") as f:
        text = f.read()
    actions = []
    for block in re.split(r"(?m)^action '", text)[1:]:
        m = re.search(r"Command Line: [(](.*)[)]", block, re.S)
        if not m:
            continue
        args = []
        for line in m.group(1).splitlines():
            line = line.strip()
            if line.endswith("\\"):
                line = line[:-1].strip()
            if len(line) >= 2 and line[0] == "'" and line[-1] == "'":
                line = line[1:-1].replace("'\\''", "'")
            args.append(line)
        # Drop the worker launch (dotnet exec CscWorker.dll --roslyn-dir=...).
        while args and not args[0].startswith("-"):
            args.pop(0)
        actions.append(args)
    return actions


def source_name(name):
    # Both sides generate assembly info and the target framework attribute under different names.
    if name.endswith(".AssemblyInfo.cs") or name.endswith(".AssemblyInfo.g.cs"):
        return "<AssemblyInfo>"
    if name.endswith(".AssemblyAttributes.cs"):
        return "<TargetFrameworkAttribute>"
    return name


def normalize(args, execroot=None):
    out = collections.Counter()
    # Like the worker, leave out an optional source that the build left empty.
    optional = [a.removeprefix("--optional-source=") for a in args if a.startswith("--optional-source=")]
    empty = {p for p in optional if execroot and os.path.isfile(os.path.join(execroot, p)) and not os.path.getsize(os.path.join(execroot, p))}
    for a in args:
        # The worker passes the build properties with -analyzerconfig after it adds the Razor sections.
        if a.startswith("--razor-config="):
            a = "-analyzerconfig:" + a.removeprefix("--razor-config=")
        elif a.startswith("--") or a in empty:
            continue
        # An absolute source path also starts with a slash.
        option = a[:1] in "/-" and re.match(r"[/\-][A-Za-z?][A-Za-z0-9?+-]*(:|$)", a) is not None
        if option:
            key, sep, val = a[1:].partition(":")
            key = key.lower()
            val = val.strip('"')
            if key in IGNORED or (not sep and key in DEFAULTS):
                continue
            if key in FILE_OPTS:
                for v in val.split(","):
                    out[key + ":" + os.path.basename(v.replace("\\", "/"))] += 1
            elif key in LIST_OPTS:
                for v in set(filter(None, re.split("[;,]", val))):
                    out[key + ":" + v] += 1
            elif key == "features":
                name, _, rest = val.partition("=")
                items = sorted(set(filter(None, rest.split(";"))))
                out["features:" + name.lower() + "=" + ";".join(i.lower() for i in items)] += 1
            else:
                out[key + sep + val.lower()] += 1
        else:
            directory = os.path.join(execroot, a) if execroot and a else ""
            # Bazel expands a source directory into the files it holds when the compile runs.
            if directory and os.path.isdir(directory):
                for base, _, files in os.walk(directory):
                    for f in files:
                        out["src:" + source_name(f)] += 1
            else:
                out["src:" + source_name(os.path.basename(a.replace("\\", "/")))] += 1
    # The target framework attribute is one generated source on the dotnet side and part of
    # <AssemblyInfo> on the Bazel side.
    if out["src:<TargetFrameworkAttribute>"]:
        del out["src:<TargetFrameworkAttribute>"]
    return out


def main():
    diag, aquery, diff_file = sys.argv[1:4]
    execroot = sys.argv[4] if len(sys.argv) > 4 else None
    d = dotnet_args(diag)
    actions = bazel_actions(aquery)
    lines = []
    if d is None or not actions:
        status = "missing"
        lines.append("No csc invocation from " + ("dotnet build" if d is None else "bazel aquery") + ".")
    else:
        dn = normalize(d)
        bn = normalize(actions[0], execroot)
        for k in sorted(set(dn) | set(bn)):
            if dn[k] != bn[k]:
                side = "dotnet only" if dn[k] > bn[k] else "bazel only"
                lines.append(f"{side}: {k}")
        if len(actions) > 1:
            lines.append(f"bazel ran {len(actions)} CSharpCompile actions, only the first was compared")
        status = "differ" if lines else "match"
    with open(diff_file, "w") as f:
        f.write("\n".join(lines) + ("\n" if lines else ""))
    print(status)


if __name__ == "__main__":
    main()
