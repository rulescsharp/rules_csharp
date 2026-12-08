using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Security;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace RulesCsharp.Tools
{
    public static class CsprojSync
    {
        public static int Main(string[] args)
        {
            string? workspace = null;
            bool checkMode = false;
            bool bootstrapLock = false;
            var descriptions = new List<string>();
            var patterns = new List<string>();
            string? outputBase = null;
            string bazel = "bazel";

            foreach (var arg in args)
            {
                if (arg.StartsWith("--workspace="))
                    workspace = arg.Substring("--workspace=".Length);
                else if (arg == "--check")
                    checkMode = true;
                else if (arg == "--bootstrap-lock")
                    bootstrapLock = true;
                else if (arg.StartsWith("--output_base="))
                    outputBase = arg.Substring("--output_base=".Length);
                else if (arg.StartsWith("--project="))
                    descriptions.Add(arg.Substring("--project=".Length));
                else if (arg.StartsWith("--bazel="))
                    bazel = arg.Substring("--bazel=".Length);
                else if (arg.StartsWith("-"))
                {
                    Console.Error.WriteLine($"Unknown flag {arg}.");
                    return 2;
                }
                else
                    patterns.Add(arg);
            }

            if (string.IsNullOrEmpty(workspace))
            {
                workspace = Environment.GetEnvironmentVariable("BUILD_WORKSPACE_DIRECTORY");
            }
            if (string.IsNullOrEmpty(workspace))
            {
                workspace = Directory.GetCurrentDirectory();
            }

            workspace = Path.GetFullPath(workspace);
            Console.WriteLine($"CsprojSync running in workspace: {workspace}");

            if (bootstrapLock)
            {
                return BootstrapLock(workspace);
            }

            string? execRoot = null;
            if (descriptions.Count == 0)
            {
                var built = BuildDescriptions(workspace, bazel, patterns.Count > 0 ? patterns : new List<string> { "//..." }, out execRoot);
                if (built == null)
                {
                    return 1;
                }
                descriptions = built;
            }
            // The build events name the execution root, <output base>/execroot/<workspace name>.
            if (outputBase == null && execRoot != null)
                outputBase = Path.GetDirectoryName(Path.GetDirectoryName(Path.TrimEndingDirectorySeparator(execRoot)));
            return WriteProjects(workspace, descriptions, checkMode, outputBase ?? FindOutputBase(workspace));
        }

        // Builds the patterns with the csharp_ide aspect and returns the description files it wrote, read from
        // the build event protocol so that macros, globs, select and generated targets all count.
        // https://bazel.build/remote/bep
        private static List<string>? BuildDescriptions(string workspace, string bazel, List<string> patterns, out string? execRoot)
        {
            execRoot = null;
            string events = Path.Combine(Path.GetTempPath(), $"csharp_ide_{Environment.ProcessId}.json");
            var psi = new ProcessStartInfo(bazel) { UseShellExecute = false, WorkingDirectory = workspace };
            psi.ArgumentList.Add("build");
            psi.ArgumentList.Add("--aspects=@rules_csharp//csharp:ide.bzl%csharp_ide");
            psi.ArgumentList.Add("--output_groups=csharp_ide");
            psi.ArgumentList.Add("--build_event_json_file=" + events);
            psi.ArgumentList.Add("--");
            foreach (var pattern in patterns)
                psi.ArgumentList.Add(pattern);
            try
            {
                using (var process = Process.Start(psi)!)
                {
                    process.WaitForExit();
                    if (process.ExitCode != 0)
                    {
                        Console.Error.WriteLine($"{bazel} build with the csharp_ide aspect exited {process.ExitCode}.");
                        return null;
                    }
                }
                // A build that uploads its events to a remote store reports bytestream uris, but the aspect
                // writes the descriptions on this machine, under the execution root at their path prefix and name.
                var found = new List<(string[]? prefix, string name, string? uri)>();
                foreach (var line in File.ReadLines(events))
                {
                    using var bepEvent = JsonDocument.Parse(line);
                    var root = bepEvent.RootElement;
                    if (root.TryGetProperty("workspaceInfo", out var info) && info.TryGetProperty("localExecRoot", out var localExecRoot))
                        execRoot = localExecRoot.GetString();
                    if (!root.TryGetProperty("namedSetOfFiles", out var set) || !set.TryGetProperty("files", out var setFiles))
                        continue;
                    foreach (var file in setFiles.EnumerateArray())
                    {
                        string name = file.GetProperty("name").GetString()!;
                        if (!name.EndsWith(".csharp_ide.json", StringComparison.Ordinal))
                            continue;
                        var prefix = file.TryGetProperty("pathPrefix", out var p) ? p.EnumerateArray().Select(e => e.GetString()!).ToArray() : null;
                        found.Add((prefix, name, file.TryGetProperty("uri", out var uri) ? uri.GetString() : null));
                    }
                }
                var files = new SortedSet<string>(StringComparer.Ordinal);
                foreach (var (prefix, name, uri) in found)
                {
                    if (prefix != null && execRoot != null)
                        files.Add(Path.Combine(prefix.Prepend(execRoot).Concat(name.Split('/')).ToArray()));
                    else if (uri != null && uri.StartsWith("file:", StringComparison.Ordinal))
                        files.Add(new Uri(uri).LocalPath);
                    else
                    {
                        Console.Error.WriteLine($"The build events give no local path for {name}.");
                        return null;
                    }
                }
                return files.ToList();
            }
            finally
            {
                File.Delete(events);
            }
        }

        // Writes <package>/<name>.bazel.csproj for each description that the csharp_ide aspect wrote.
        // External repositories live under <output base>/external. The bazel-<workspace> link only shows those
        // the last build used, so follow it to the output base when it is there.
        private static string? FindOutputBase(string workspace)
        {
            var link = new DirectoryInfo(Path.Combine(workspace, "bazel-" + Path.GetFileName(workspace)));
            var execRoot = link.Exists ? link.ResolveLinkTarget(true) : null;
            return execRoot == null ? null : Path.GetDirectoryName(Path.GetDirectoryName(execRoot.FullName));
        }

        private static int WriteProjects(string workspace, List<string> descriptions, bool checkMode, string? outputBase)
        {
            int errorCount = 0;
            var projects = new List<string>();
            // A target without target_framework builds for the framework of each target that depends on it, so
            // the build can describe it once per framework. Its project takes the lowest of them, which the
            // project of every dependent can reference, and whose ref assembly is the one their references name.
            var described = new Dictionary<string, JsonElement>(StringComparer.Ordinal);
            foreach (var description in descriptions)
            {
                if (!File.Exists(description))
                {
                    Console.Error.WriteLine($"Missing csharp_ide description {description}. Another bazel command may have changed the outputs, so run sync again.");
                    return 1;
                }
                using var json = JsonDocument.Parse(File.ReadAllText(description));
                var candidate = json.RootElement.Clone();
                string label = candidate.GetProperty("label").GetString()!;
                if (!label.StartsWith("//"))
                {
                    // External targets have no directory in the workspace to hold a project.
                    continue;
                }
                if (!described.TryGetValue(label, out var other) || Before(candidate, other))
                    described[label] = candidate;
            }
            foreach (var project in described.Values)
            {
                string package = project.GetProperty("package").GetString()!;
                string name = project.GetProperty("name").GetString()!;
                string csprojFile = Path.Combine(workspace, package, name + ".bazel.csproj");
                string content = GenerateProject(workspace, project, out string built);
                projects.Add(Path.Combine(package, name + ".bazel.csproj").Replace('\\', '/'));
                if (checkMode)
                {
                    if (!File.Exists(csprojFile) || Normalize(File.ReadAllText(csprojFile)) != Normalize(content))
                    {
                        Console.Error.WriteLine($"Out-of-sync csproj: {csprojFile}");
                        errorCount++;
                    }
                    continue;
                }
                Directory.CreateDirectory(Path.GetDirectoryName(csprojFile)!);
                File.WriteAllText(csprojFile, content, new UTF8Encoding(false));
                if (outputBase != null)
                {
                    // The output base is a path on this machine, so it goes next to the restore output and the
                    // project itself stays the same on every machine.
                    string props = Path.Combine(workspace, package, "obj", name, "bazel.props");
                    Directory.CreateDirectory(Path.GetDirectoryName(props)!);
                    string external = SecurityElement.Escape(Path.Combine(outputBase, "external").Replace('\\', '/') + "/");
                    string ide = SecurityElement.Escape(Path.Combine(outputBase, "csharp_ide", package, name).Replace('\\', '/') + "/");
                    string execRoot = SecurityElement.Escape(Path.Combine(outputBase, "execroot", "_main").Replace('\\', '/') + "/");
                    File.WriteAllText(props, $"<Project>\n  <PropertyGroup>\n    <BazelExecRoot Condition=\"'$(BazelExecRoot)' == ''\">{execRoot}</BazelExecRoot>\n    <BazelExternal Condition=\"'$(BazelExternal)' == ''\">{external}</BazelExternal>\n    <BaseOutputPath>{ide}bin/</BaseOutputPath>\n    <BaseIntermediateOutputPath>{ide}obj/</BaseIntermediateOutputPath>\n  </PropertyGroup>\n{built}</Project>\n", new UTF8Encoding(false));
                }
                Console.WriteLine($"Synchronized: {csprojFile}");
            }
            // One solution at the workspace root lists the projects of this sync. The .slnx format is what
            // dotnet new sln writes since SDK 10, and it is plain XML, so the same file is written on every machine.
            // https://learn.microsoft.com/dotnet/core/whats-new/dotnet-10/sdk#dotnet-new-sln-now-defaults-to-slnx
            string solutionFile = Path.Combine(workspace, SolutionName);
            string solution = GenerateSolution(projects);
            if (checkMode)
            {
                if (!File.Exists(solutionFile) || Normalize(File.ReadAllText(solutionFile)) != Normalize(solution))
                {
                    Console.Error.WriteLine($"Out-of-sync solution: {solutionFile}");
                    errorCount++;
                }
            }
            else
            {
                File.WriteAllText(solutionFile, solution, new UTF8Encoding(false));
                Console.WriteLine($"Synchronized: {solutionFile}");
            }
            if (errorCount > 0)
            {
                Console.Error.WriteLine($"Check failed: {errorCount} files out of sync.");
                return 1;
            }
            return 0;
        }

        // The lower framework first, then the ref assembly path, so the order of the build events never matters.
        private static bool Before(JsonElement a, JsonElement b)
        {
            int byFramework = FrameworkVersion(a).CompareTo(FrameworkVersion(b));
            if (byFramework != 0)
                return byFramework < 0;
            return string.CompareOrdinal(a.GetProperty("ref_assembly").GetString(), b.GetProperty("ref_assembly").GetString()) < 0;
        }

        // netX.Y as a version, and 0.0 for monikers such as netstandard2.0 that every netX.Y project can reference.
        private static Version FrameworkVersion(JsonElement project)
        {
            string framework = project.GetProperty("target_framework").GetString()!;
            return framework.StartsWith("net") && Version.TryParse(framework.Substring(3), out var version) ? version : new Version(0, 0);
        }

        internal const string SolutionName = "bazel.slnx";

        internal static string GenerateSolution(IEnumerable<string> projects)
        {
            var sb = new StringBuilder();
            sb.AppendLine("<Solution>");
            foreach (var project in projects.Distinct().OrderBy(p => p, StringComparer.Ordinal))
                sb.AppendLine($"  <Project Path=\"{SecurityElement.Escape(project)}\" />");
            sb.AppendLine("</Solution>");
            return sb.ToString();
        }

        internal static string GenerateProject(string workspace, JsonElement project, out string built)
        {
            string package = project.GetProperty("package").GetString()!;
            string name = project.GetProperty("name").GetString()!;
            string sdk = project.GetProperty("sdk").GetString()!;
            string projectDir = Path.Combine(workspace, package);
            string up = string.Concat(Enumerable.Repeat("../", package.Split('/', StringSplitOptions.RemoveEmptyEntries).Length));
            List<string> Strings(string field) => project.GetProperty(field).EnumerateArray().Select(e => e.GetString()!).ToList();
            string X(string value) => SecurityElement.Escape(value);

            // Sources are in the workspace. Generated files are under the execution root and external files under
            // the output base, which obj/<name>/bazel.props names on this machine.
            string Source(string path) => Path.GetRelativePath(projectDir, Path.Combine(workspace, path)).Replace('\\', '/');
            string ExecRoot(string path) => path.StartsWith("external/") ? "$(BazelExternal)" + path.Substring("external/".Length) : "$(BazelExecRoot)" + path;

            var sb = new StringBuilder();
            sb.AppendLine("<Project>");
            sb.AppendLine("  <!-- Generated by @rules_csharp//csharp:sync from " + X(project.GetProperty("label").GetString()!) + ". Do not edit. -->");
            // sync writes the output base of this machine to obj/<name>/bazel.props. It also moves the IDE build
            // and restore output there, out of the source tree, where glob(["**/*.cs"]) would pick up its .cs files.
            sb.AppendLine($"  <Import Project=\"obj/{X(name)}/bazel.props\" Condition=\"Exists('obj/{X(name)}/bazel.props')\" />");
            sb.AppendLine("  <PropertyGroup>");
            // Each project in a directory restores into its own obj folder, builds into its own bin folder
            // and never touches the workspace lock file. The obj folder must be set before Sdk.props.
            sb.AppendLine($"    <BaseOutputPath Condition=\"'$(BaseOutputPath)' == ''\">bin/{X(name)}/</BaseOutputPath>");
            sb.AppendLine($"    <BaseIntermediateOutputPath Condition=\"'$(BaseIntermediateOutputPath)' == ''\">obj/{X(name)}/</BaseIntermediateOutputPath>");
            sb.AppendLine($"    <NuGetLockFilePath>$(BaseIntermediateOutputPath)packages.lock.json</NuGetLockFilePath>");
            sb.AppendLine("  </PropertyGroup>");
            sb.AppendLine($"  <Import Project=\"Sdk.props\" Sdk=\"{X(sdk)}\" />");
            sb.AppendLine("  <PropertyGroup>");
            sb.AppendLine($"    <BazelExecRoot Condition=\"'$(BazelExecRoot)' == ''\">$([MSBuild]::NormalizeDirectory('$(MSBuildThisFileDirectory){up}'))</BazelExecRoot>");
            sb.AppendLine($"    <BazelExternal Condition=\"'$(BazelExternal)' == ''\">$(BazelExecRoot)external/</BazelExternal>");
            sb.AppendLine($"    <TargetFramework>{X(project.GetProperty("target_framework").GetString()!)}</TargetFramework>");
            sb.AppendLine($"    <OutputType>{X(project.GetProperty("output_type").GetString()!)}</OutputType>");
            sb.AppendLine($"    <AssemblyName>{X(project.GetProperty("output_assembly").GetString()!)}</AssemblyName>");
            // Projects that depend on this one reference the reference assembly Bazel builds for it. Reporting
            // that file as TargetRefPath lets the IDE match those references to this project, so navigation
            // lands in these sources. dotnet build leaves it alone because no reference assembly is produced here.
            sb.AppendLine("    <ProduceReferenceAssembly>false</ProduceReferenceAssembly>");
            sb.AppendLine("    <EnableDefaultItems>false</EnableDefaultItems>");
            sb.AppendLine($"    <ImplicitUsings>{(project.GetProperty("implicit_usings").GetBoolean() ? "enable" : "disable")}</ImplicitUsings>");
            string langversion = project.GetProperty("langversion").GetString()!;
            if (langversion.Length > 0)
                sb.AppendLine($"    <LangVersion>{X(langversion)}</LangVersion>");
            if (project.GetProperty("allow_unsafe_blocks").GetBoolean())
                sb.AppendLine("    <AllowUnsafeBlocks>true</AllowUnsafeBlocks>");
            if (!project.GetProperty("generate_assembly_info").GetBoolean())
                sb.AppendLine("    <GenerateAssemblyInfo>false</GenerateAssemblyInfo>");
            sb.AppendLine($"    <Nullable>{X(project.GetProperty("nullable").GetString()!)}</Nullable>");
            var razorSources = Strings("razor_sources");
            // Bazel compiles Razor files in the namespace of the output assembly, where MSBuild defaults to the project name.
            if (razorSources.Count > 0)
                sb.AppendLine($"    <RootNamespace>{X(project.GetProperty("output_assembly").GetString()!)}</RootNamespace>");
            // -1 is the target framework default, which the SDK picks too.
            int warningLevel = project.GetProperty("warning_level").GetInt32();
            if (warningLevel >= 0)
                sb.AppendLine($"    <WarningLevel>{warningLevel}</WarningLevel>");
            if (project.GetProperty("warn_as_error").GetBoolean())
                sb.AppendLine("    <TreatWarningsAsErrors>true</TreatWarningsAsErrors>");
            var nowarn = Strings("nowarn");
            if (nowarn.Count > 0)
                sb.AppendLine($"    <NoWarn>$(NoWarn);{X(string.Join(";", nowarn))}</NoWarn>");
            var defines = Strings("defines");
            if (defines.Count > 0)
                sb.AppendLine($"    <DefineConstants>$(DefineConstants);{X(string.Join(";", defines))}</DefineConstants>");
            sb.AppendLine("  </PropertyGroup>");

            var items = new List<string>();
            items.AddRange(Strings("sources").Select(p => $"<Compile Include=\"{X(Source(p))}\" />"));
            // The Web SDK takes .razor and .cshtml Content items as the inputs of its Razor source generator, even without
            // default items.
            items.AddRange(razorSources.Where(p => !p.StartsWith("bazel-out/")).Select(p => $"<Content Include=\"{X(Source(p))}\" />"));
            items.AddRange(Strings("usings").Select(u => $"<Using Include=\"{X(u)}\" />"));
            // The Web SDK already references ASP.NET Core.
            items.AddRange(Strings("framework_references")
                .Where(f => !(f == "Microsoft.AspNetCore.App" && sdk == "Microsoft.NET.Sdk.Web"))
                .Select(f => $"<FrameworkReference Include=\"{X(f)}\" />"));
            // Paths under bazel-out name the configuration, which holds the host CPU (k8, darwin_arm64, x64_windows),
            // so they go to obj/<name>/bazel.props with the output base and the project stays the same on every machine.
            var outputs = new List<string>();
            foreach (var path in Strings("references"))
            {
                string file = Path.GetFileName(path);
                string assembly = file.EndsWith(".ref.dll") ? file[..^".ref.dll".Length] : Path.GetFileNameWithoutExtension(file);
                outputs.Add($"<Reference Include=\"{X(assembly)}\" HintPath=\"{X(ExecRoot(path))}\" />");
            }
            outputs.AddRange(Strings("generated_sources").Select(p => $"<Compile Include=\"{X(ExecRoot(p))}\" />"));
            // A generated Razor file keeps the path in its package that Bazel names it by.
            outputs.AddRange(razorSources.Where(p => p.StartsWith("bazel-out/")).Select(p =>
                $"<Content Include=\"{X(ExecRoot(p))}\" Link=\"{X(string.Join('/', p.Split('/').Skip(3 + (package.Length > 0 ? package.Split('/').Length : 0))))}\" />"));
            outputs.AddRange(Strings("analyzers").Select(p => $"<Analyzer Include=\"{X(ExecRoot(p))}\" />"));
            built = $"  <PropertyGroup>\n    <TargetRefPath>{X(ExecRoot(project.GetProperty("ref_assembly").GetString()!))}</TargetRefPath>\n  </PropertyGroup>\n"
                + (outputs.Count > 0 ? "  <ItemGroup>\n" + string.Concat(outputs.Select(o => "    " + o + "\n")) + "  </ItemGroup>\n" : "");
            if (items.Count > 0)
            {
                sb.AppendLine("  <ItemGroup>");
                foreach (var item in items)
                    sb.AppendLine("    " + item);
                sb.AppendLine("  </ItemGroup>");
            }
            sb.AppendLine($"  <Import Project=\"Sdk.targets\" Sdk=\"{X(sdk)}\" />");
            sb.AppendLine("</Project>");
            return sb.ToString();
        }

        private static int BootstrapLock(string workspace)
        {
            var packages = new SortedDictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            var frameworks = new SortedSet<string>(StringComparer.OrdinalIgnoreCase);
            string propsFile = Path.Combine(workspace, "Directory.Packages.props");
            if (File.Exists(propsFile))
            {
                // Central versions fill in PackageReferences that carry no Version.
                foreach (Match m in Regex.Matches(File.ReadAllText(propsFile), @"<PackageVersion\s+Include=""([^""]+)""\s+Version=""([^""]+)""", RegexOptions.IgnoreCase))
                    packages[m.Groups[1].Value] = m.Groups[2].Value;
            }
            var csprojFiles = Directory.GetFiles(workspace, "*.csproj", SearchOption.AllDirectories)
                .Where(p => !p.EndsWith(".bazel.csproj") && !Path.GetRelativePath(workspace, p).Split('/', '\\').Any(d => d.StartsWith(".") || d.StartsWith("bazel-") || d is "bin" or "obj"));

            foreach (var file in csprojFiles)
            {
                string content = File.ReadAllText(file);
                foreach (Match m in Regex.Matches(content, @"<PackageReference\s+[^>]+>", RegexOptions.IgnoreCase))
                {
                    var idMatch = Regex.Match(m.Value, @"Include=""([^""]+)""", RegexOptions.IgnoreCase);
                    var verMatch = Regex.Match(m.Value, @"Version=""([^""]+)""", RegexOptions.IgnoreCase);
                    if (idMatch.Success && verMatch.Success)
                        packages[idMatch.Groups[1].Value] = verMatch.Groups[1].Value;
                }
                foreach (Match m in Regex.Matches(content, @"<TargetFrameworks?>([^<]+)<", RegexOptions.IgnoreCase))
                    frameworks.UnionWith(m.Groups[1].Value.Split(';', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries));
            }

            string lockFile = Path.Combine(workspace, "packages.lock.json");
            if (!File.Exists(lockFile))
            {
                // Restore one project that references every package, so the workspace gets a single lock
                // file with real content hashes. It sits in the workspace so its NuGet.Config applies.
                string scratch = Path.Combine(workspace, ".bootstrap-lock");
                Directory.CreateDirectory(scratch);
                try
                {
                    var sb = new StringBuilder();
                    sb.AppendLine("<Project Sdk=\"Microsoft.NET.Sdk\">");
                    if (frameworks.Count > 0)
                    {
                        sb.AppendLine("  <PropertyGroup>");
                        sb.AppendLine($"    <TargetFrameworks>{string.Join(';', frameworks)}</TargetFrameworks>");
                        sb.AppendLine("  </PropertyGroup>");
                    }
                    sb.AppendLine("  <ItemGroup>");
                    foreach (var kvp in packages)
                        sb.AppendLine($"    <PackageReference Include=\"{kvp.Key}\" Version=\"{kvp.Value}\" />");
                    sb.AppendLine("  </ItemGroup>");
                    sb.AppendLine("</Project>");
                    string project = Path.Combine(scratch, "BootstrapLock.csproj");
                    File.WriteAllText(project, sb.ToString(), Encoding.UTF8);

                    string? root = Environment.GetEnvironmentVariable("DOTNET_ROOT");
                    string dotnet = !string.IsNullOrEmpty(root) && File.Exists(Path.Combine(root, OperatingSystem.IsWindows() ? "dotnet.exe" : "dotnet"))
                        ? Path.Combine(root, OperatingSystem.IsWindows() ? "dotnet.exe" : "dotnet")
                        : "dotnet";
                    var psi = new System.Diagnostics.ProcessStartInfo(dotnet) { WorkingDirectory = scratch, UseShellExecute = false };
                    foreach (var arg in new[] { "restore", project, "--use-lock-file", "-p:NuGetLockFilePath=" + lockFile, "-p:ManagePackageVersionsCentrally=false" })
                        psi.ArgumentList.Add(arg);
                    System.Diagnostics.Process proc;
                    try
                    {
                        proc = System.Diagnostics.Process.Start(psi)!;
                    }
                    catch (System.ComponentModel.Win32Exception e)
                    {
                        Console.Error.WriteLine($"--bootstrap-lock needs a .NET SDK to run dotnet restore. Set DOTNET_ROOT or put dotnet on PATH. ({e.Message})");
                        return 1;
                    }
                    using (proc)
                    {
                        proc.WaitForExit();
                        if (proc.ExitCode != 0 || !File.Exists(lockFile))
                        {
                            Console.Error.WriteLine($"dotnet restore failed, so no packages.lock.json was written. Fix the errors above and run --bootstrap-lock again.");
                            if (File.Exists(lockFile)) File.Delete(lockFile);
                            return 1;
                        }
                    }
                    Console.WriteLine($"Restored lockfile via dotnet restore: {lockFile}");
                }
                finally
                {
                    Directory.Delete(scratch, true);
                }
            }

            if (!File.Exists(propsFile))
            {
                var sb = new StringBuilder();
                sb.AppendLine("<Project>");
                sb.AppendLine("  <PropertyGroup>");
                sb.AppendLine("    <ManagePackageVersionsCentrally>true</ManagePackageVersionsCentrally>");
                sb.AppendLine("  </PropertyGroup>");
                sb.AppendLine("  <ItemGroup>");
                foreach (var kvp in packages)
                {
                    sb.AppendLine($"    <PackageVersion Include=\"{kvp.Key}\" Version=\"{kvp.Value}\" />");
                }
                sb.AppendLine("  </ItemGroup>");
                sb.AppendLine("</Project>");
                File.WriteAllText(propsFile, sb.ToString(), Encoding.UTF8);
                Console.WriteLine($"Bootstrapped: {propsFile}");
            }
            return 0;
        }

        private static string Normalize(string s) => s.Replace("\r\n", "\n").Trim();
    }
}
