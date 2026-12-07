"""An executable that runs the toolchain's pinned dotnet CLI."""

load(":common.bzl", "CSHARP_TOOLCHAIN", "TARGET_FRAMEWORK_FLAG_ATTR", "csharp_toolchain")

# bazel run starts in the runfiles tree, so the launcher changes to the directory bazel run was called from.
# The muxer is found next to the launcher's .runfiles, from the root of a runfiles tree the launcher is part
# of, or through RUNFILES_MANIFEST_FILE and then its own manifest, since Windows has no runfiles tree by default.
_SH = """#!/usr/bin/env bash
set -euo pipefail
here="$(dirname "${{BASH_SOURCE[0]}}")"
dotnet=""
for candidate in "${{BASH_SOURCE[0]}}.runfiles/{rlocation}" "$here/{to_root}{rlocation}" "${{RUNFILES_DIR:-/nonexistent}}/{rlocation}"; do
    if [ -f "$candidate" ]; then
        dotnet="$candidate"
        break
    fi
done
for manifest in "${{RUNFILES_MANIFEST_FILE:-}}" "${{BASH_SOURCE[0]}}.runfiles_manifest"; do
    if [ -z "$dotnet" ] && [ -f "$manifest" ]; then
        while read -r key value; do
            if [ "$key" = "{rlocation}" ] && [ -f "$value" ]; then
                dotnet="$value"
            fi
        done < "$manifest"
    fi
done
if [ -z "$dotnet" ]; then
    echo "Cannot find {rlocation} in the runfiles." >&2
    exit 1
fi
export DOTNET_ROOT="$(cd "$(dirname "$dotnet")" && pwd)"
export DOTNET_MULTILEVEL_LOOKUP=0
export DOTNET_CLI_TELEMETRY_OPTOUT=1
export DOTNET_NOLOGO=1
export DOTNET_SKIP_FIRST_TIME_EXPERIENCE=1
if [ -n "${{BUILD_WORKING_DIRECTORY:-}}" ]; then
    cd "$BUILD_WORKING_DIRECTORY"
fi
exec "$dotnet" "$@"
"""

_BAT = """@echo off
setlocal
set "DOTNET=%~dp0{to_root}{rlocation}"
if exist "%DOTNET%" goto found
set "DOTNET=%~f0.runfiles\\{rlocation}"
if exist "%DOTNET%" goto found
set "MANIFEST=%RUNFILES_MANIFEST_FILE%"
call :lookup
if exist "%DOTNET%" goto found
set "MANIFEST=%~f0.runfiles_manifest"
call :lookup
if exist "%DOTNET%" goto found
echo Cannot find {manifest_key} in the runfiles. 1>&2
exit /b 1
:found
for %%I in ("%DOTNET%") do set "DOTNET_ROOT=%%~dpI"
set "DOTNET_ROOT=%DOTNET_ROOT:~0,-1%"
set DOTNET_MULTILEVEL_LOOKUP=0
set DOTNET_CLI_TELEMETRY_OPTOUT=1
set DOTNET_NOLOGO=1
set DOTNET_SKIP_FIRST_TIME_EXPERIENCE=1
if not "%BUILD_WORKING_DIRECTORY%"=="" cd /d "%BUILD_WORKING_DIRECTORY%"
"%DOTNET%" %*
exit /b %ERRORLEVEL%
:lookup
set "DOTNET="
if "%MANIFEST%"=="" exit /b 0
if not exist "%MANIFEST%" exit /b 0
for /f "usebackq tokens=1* delims= " %%A in ("%MANIFEST%") do if "%%A"=="{manifest_key}" set "DOTNET=%%B"
if defined DOTNET set "DOTNET=%DOTNET:/=\\%"
exit /b 0
"""

def _rlocation_path(ctx, f):
    # A file from another repository has a short path of ../<repo>/<path>.
    if f.short_path.startswith("../"):
        return f.short_path[3:]
    return ctx.workspace_name + "/" + f.short_path

def _dotnet_cli_impl(ctx):
    toolchain = csharp_toolchain(ctx)
    is_windows = "win" in toolchain.host_rid
    rlocation = _rlocation_path(ctx, toolchain.dotnet_muxer)
    to_root = "../" * (len(ctx.label.package.split("/")) + 1 if ctx.label.package else 1)
    launcher = ctx.actions.declare_file(ctx.label.name + (".bat" if is_windows else ""))
    if is_windows:
        content = _BAT.format(
            manifest_key = rlocation,
            rlocation = rlocation.replace("/", "\\"),
            to_root = to_root.replace("/", "\\"),
        )
    else:
        content = _SH.format(rlocation = rlocation, to_root = to_root)
    ctx.actions.write(output = launcher, content = content, is_executable = True)
    runfiles = ctx.runfiles(
        files = [toolchain.dotnet_muxer],
        transitive_files = toolchain.sdk_files,
    )
    return [DefaultInfo(executable = launcher, runfiles = runfiles)]

dotnet_cli = rule(
    doc = "Runs the dotnet CLI of the resolved C# toolchain in the directory `bazel run` was called from.",
    implementation = _dotnet_cli_impl,
    executable = True,
    attrs = {"_target_framework_flag": TARGET_FRAMEWORK_FLAG_ATTR},
    toolchains = [CSHARP_TOOLCHAIN],
)
