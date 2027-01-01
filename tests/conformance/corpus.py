#!/usr/bin/env python3
"""Record and compare the projects of the repositories tests/conformance/corpus.sh builds."""
import json
import os
import re
import subprocess
import sys


def load(path, default=None):
    if not os.path.exists(path):
        return default
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def save(path, data):
    with open(path, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=2)
        f.write("\n")


def run(seconds, cmd, log=None, env=None):
    output = open(log, "w", encoding="utf-8") if log else subprocess.PIPE
    try:
        p = subprocess.run(
            ["timeout", "--kill-after=30", str(seconds)] + cmd,
            stdout=output,
            stderr=subprocess.STDOUT if log else subprocess.DEVNULL,
            text=True,
            encoding="utf-8",
            errors="replace",
            env=env,
        )
        return p.returncode, "" if log else p.stdout
    finally:
        if log:
            output.close()


def label(project):
    directory, filename = os.path.split(project)
    return "//" + directory + ":" + os.path.splitext(filename)[0]


def discover(ws, logs, excluded):
    projects = []
    for directory, dirs, files in os.walk(ws):
        dirs[:] = [
            d for d in dirs
            if d not in ("bin", "obj") and not d.startswith(("bazel-", "."))
            and not os.path.islink(os.path.join(directory, d))
        ]
        for f in files:
            if f.endswith(".csproj") and not f.endswith(".bazel.csproj"):
                projects.append(os.path.relpath(os.path.join(directory, f), ws).replace(os.sep, "/"))
    projects.sort()
    remove = [p for p in excluded.split(",") if p and p != "-"]
    for p in remove:
        os.remove(os.path.join(ws, p))
    projects = [p for p in projects if p not in remove]
    data = load(os.path.join(logs, "result.json"))
    if remove:
        data["notes"].append(str(len(remove)) + " MAUI projects excluded")
    data["projects"] = projects
    save(os.path.join(logs, "result.json"), data)


def read(path):
    if not os.path.exists(path):
        return ""
    with open(path, encoding="utf-8", errors="replace") as f:
        return f.read()


def write(path, text):
    with open(path, "w", encoding="utf-8") as f:
        f.write(text)


def generated(ws, project):
    # sync names each target after its project.
    build = os.path.join(ws, os.path.dirname(project), "BUILD.bazel")
    name = os.path.splitext(os.path.basename(project))[0]
    for m in re.finditer(r"(?ms)^csharp_(?:library|binary|test)\(\n(.*?)^\)", read(build)):
        body = m.group(1)
        if re.search(r"(?m)^    name = " + re.escape(json.dumps(name)) + r",?$", body):
            tfm = re.search(r'(?m)^    target_framework = "([^"]*)"', body)
            return True, tfm.group(1) if tfm else ""
    return False, ""


def cell(text):
    return str(text).replace("|", "\\|").replace("\r", " ").replace("\n", " ")


def compare_projects(ws, logs, dotnet, execroot=""):
    data = load(os.path.join(logs, "result.json"))
    built = set(built_targets(ws, logs, data))
    actions = {}
    for block in re.split(r"(?m)^action '", read(os.path.join(logs, "aquery.txt")))[1:]:
        m = re.search(r"(?m)^  Target: (.*)$", block)
        if m:
            actions.setdefault(m.group(1).strip(), []).append("action '" + block)

    # Markers identify the project of each compiler command. Serial MSBuild keeps the markers and
    # commands of different projects from interleaving.
    hook = os.path.join(logs, "record.targets")
    write(hook, """<Project>
  <Target Name="ConformanceRecordCompilerOutput" BeforeTargets="CoreCompile">
    <Message Importance="High" Text="Conformance project: $(MSBuildProjectFullPath)|$(TargetFramework)" />
  </Target>
  <Target Name="ConformanceRecordCompilerEnd" AfterTargets="CoreCompile">
    <Message Importance="High" Text="Conformance end" />
  </Target>
</Project>
""")
    env = dict(os.environ, CustomAfterMicrosoftCommonTargets=hook)
    commands = {}
    diag = os.path.join(logs, "diag.log")
    rows = []

    def command_for(project, tfm):
        if (project, tfm.lower()) in commands:
            return commands[(project, tfm.lower())]
        if not tfm:
            values = [v for (other, _), v in commands.items() if other == project]
            if len(values) == 1:
                return values[0]
        return None

    for i, project in enumerate(data["projects"]):
        target = label(project)
        exists, tfm = generated(ws, project)
        bz = target in built
        notes = []
        if not exists:
            notes.append("sync --from-csproj wrote no target")
        elif not bz:
            notes.append("Bazel build failed")

        args = []
        status, props = run(60, [dotnet, "msbuild", project, "-getProperty:TargetFramework,TargetFrameworks"])
        p = {}
        if status == 0:
            try:
                p = json.loads(props)["Properties"]
            except (ValueError, KeyError):
                pass
        multiple = [x.strip() for x in p.get("TargetFrameworks", "").split(";") if x.strip()]
        if not p.get("TargetFramework") and multiple:
            tfm = tfm or next((x for x in multiple if re.fullmatch(r"net\d+\.\d+", x, re.I)), multiple[0])
            args = ["-f", tfm]
        elif not tfm:
            tfm = p.get("TargetFramework", "")

        errors = []

        def build(extra):
            status, _ = run(300, [dotnet, "build", project, "-m:1", "-v:diag"] + args + extra, diag, env)
            current = None
            with open(diag, encoding="utf-8", errors="replace") as f:
                for line in f:
                    s = line.strip()
                    if s.startswith("Conformance project: "):
                        value = re.sub(r"\s*\(TaskId:\d+\)\s*$", "", s[len("Conformance project: "):])
                        source, _, framework = value.rpartition("|")
                        current = (os.path.relpath(source, ws).replace(os.sep, "/"), framework.lower())
                    elif s.startswith("Conformance end"):
                        current = None
                    elif current and re.search(r"[/\\]csc(\.dll)? ", line) and "PathToTool" not in line:
                        if extra or current not in commands:
                            commands[current] = line
                    elif re.search(r"(?:error [A-Z]+[0-9]+\s*:|Timed out after )", line) and len(errors) < 5:
                        errors.append(line)
            return status

        status = build([])
        if status == 0 and bz and command_for(project, tfm) is None:
            status = build(["--no-incremental"])
        if status != 0:
            fallback = "timed out" if status in (124, 137) else "exit " + str(status)
            error = fallback
            for line in errors:
                m = re.search(r"(?:error [A-Z]+[0-9]+\s*:.*|Timed out after .*)", line)
                if m:
                    error = m.group(0).strip()[:200]
                    break
            notes.append("dotnet build failed: " + error)

        match = False
        if bz and status == 0:
            one_d = os.path.join(logs, "current.csc.log")
            one_b = os.path.join(logs, "current.aquery.txt")
            diff = os.path.join(logs, str(i) + ".diff.txt")
            write(one_d, command_for(project, tfm) or "")
            write(one_b, "".join(actions.get(target, [])))
            code, out = run(60, [sys.executable, os.path.join(os.path.dirname(__file__), "compare.py"), one_d, one_b, diff, execroot])
            if code != 0:
                notes.append("comparison failed")
            elif out.strip() == "match":
                match = True
            else:
                notes.append("compiler inputs " + out.strip())
            os.remove(one_b)
            os.remove(one_d)

        row = {"project": project, "dotnet": "yes" if status == 0 else "no",
               "bazel": "yes" if bz else "no", "match": "yes" if match else "no",
               "note": ", ".join(notes)}
        rows.append(row)
        print(project + ": dotnet build " + row["dotnet"] + ", Bazel build " + row["bazel"] +
              ", compiler inputs match " + row["match"], flush=True)

    if os.path.exists(diag):
        os.remove(diag)
    data["rows"] = rows
    save(os.path.join(logs, "result.json"), data)


def built_targets(ws, logs, data):
    built = set()
    for line in read(os.path.join(logs, "bep.json")).splitlines():
        try:
            event = json.loads(line)
        except ValueError:
            continue
        target = event.get("id", {}).get("targetCompleted", {}).get("label")
        if target and event.get("completed", {}).get("success"):
            built.add(target)
    return [label(p) for p in data.get("projects", [])
            if label(p) in built and generated(ws, p)[0]]


def report(work, table):
    counts = [0, 0, 0, 0]
    lines = [
        "# dotnet build conformance for open-source repositories",
        "",
        "Each repository is built at the pinned commit with the BUILD files that " + tick("sync --from-csproj") + " writes, with no edits.",
        "",
        "| Repository | Projects found | Built by Bazel | Matching dotnet build | Notes |",
        "| --- | ---: | ---: | ---: | --- |",
    ]
    details = []
    for logs in load(os.path.join(work, "order.json"), []):
        data = load(os.path.join(logs, "result.json"))
        projects = data["projects"]
        rows = {r["project"]: r for r in data["rows"]}
        bz = sum(r["bazel"] == "yes" for r in rows.values())
        matched = sum(r["match"] == "yes" for r in rows.values())
        dn = sum(r["dotnet"] == "yes" for r in rows.values())
        counts = [a + b for a, b in zip(counts, [len(projects), bz, matched, dn])]
        link = "[" + tick(data["repo"]) + "](https://github.com/" + data["repo"] + "/tree/" + data["commit"] + ")"
        lines.append("| " + " | ".join(map(cell, [link, len(projects), bz, matched, ", ".join(data["notes"])])) + " |")
        if projects:
            details += [
                "", "## " + data["repo"], "",
                "| Project | dotnet build | Bazel build, no hand edits | Compiler inputs match | Notes |",
                "| --- | --- | --- | --- | --- |",
            ]
            for project in projects:
                r = rows.get(project, {"dotnet": "no", "bazel": "no", "match": "no", "note": "not built"})
                details.append("| " + " | ".join(map(cell, [tick(project), r["dotnet"], r["bazel"], r["match"], r["note"]])) + " |")
    lines.append(f"| Total | {counts[0]} | {counts[1]} | {counts[2]} | |")
    lines += ["", "| Check | Passed | Rate |", "| --- | --- | --- |"]
    n = counts[0]
    for name, passed in [("dotnet build", counts[3]), ("Bazel build, no hand edits", counts[1]),
                         ("Compiler inputs match", counts[2])]:
        rate = (passed * 100 + n // 2) // n if n else 0
        lines.append(f"| {name} | {passed} of {n} | {rate}% |")
    write(table, "\n".join(lines + details) + "\n")


def tick(s):
    return "`" + s + chr(96)


def main():
    mode = sys.argv[1]
    if mode == "init":
        work, logs, repo, commit = sys.argv[2:]
        save(os.path.join(logs, "result.json"),
             {"repo": repo, "commit": commit, "notes": [], "projects": [], "rows": []})
        path = os.path.join(work, "order.json")
        order = load(path, [])
        order.append(logs)
        save(path, order)
    elif mode == "discover":
        discover(*sys.argv[2:])
    elif mode == "note":
        logs, note = sys.argv[2:]
        path = os.path.join(logs, "result.json")
        data = load(path)
        data["notes"].append(note)
        save(path, data)
    elif mode == "sdk":
        path = os.path.join(sys.argv[2], "global.json")
        with open(path, encoding="utf-8-sig") as f:
            data = json.load(f)
        data.setdefault("sdk", {})["rollForward"] = "latestMajor"
        save(path, data)
    elif mode == "module":
        ws, sdk = sys.argv[2:]
        path = os.path.join(ws, "MODULE.bazel")
        line = 'csharp.toolchain(dotnet_versions = ["8.0.428", "9.0.321", "10.0.116", "' + sdk + '"])\n'
        use = 'use_repo(csharp, "dotnet_toolchains")'
        write(path, read(path).replace(use, line + use))
    elif mode == "built":
        ws, logs = sys.argv[2:]
        for target in built_targets(ws, logs, load(os.path.join(logs, "result.json"))):
            print(target)
    elif mode == "compare":
        compare_projects(*sys.argv[2:])
    elif mode == "report":
        report(*sys.argv[2:])
    else:
        raise SystemExit("Unknown command: " + mode)


if __name__ == "__main__":
    main()
