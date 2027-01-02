using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Security;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using System.Threading.Tasks;

namespace RulesCsharp.Tools
{
    public static class CsprojSync
    {
        public static int Main(string[] args)
        {
            string? workspace = null;
            bool checkMode = false;
            bool bootstrapLock = false;
            bool fromCsproj = false;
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
                else if (arg == "--from-csproj")
                    fromCsproj = true;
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
                return BootstrapLock(workspace, ToolchainDotnet());
            }
            if (fromCsproj)
            {
                return FromCsproj(workspace, ToolchainDotnet());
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
                WriteIfChanged(csprojFile, content, new UTF8Encoding(false));
                if (outputBase != null)
                {
                    // The output base is a path on this machine, so it goes next to the restore output and the
                    // project itself stays the same on every machine.
                    string props = Path.Combine(workspace, package, "obj", name, "bazel.props");
                    Directory.CreateDirectory(Path.GetDirectoryName(props)!);
                    string external = SecurityElement.Escape(Path.Combine(outputBase, "external").Replace('\\', '/') + "/");
                    string ide = SecurityElement.Escape(Path.Combine(outputBase, "csharp_ide", package, name).Replace('\\', '/') + "/");
                    string execRoot = SecurityElement.Escape(Path.Combine(outputBase, "execroot", "_main").Replace('\\', '/') + "/");
                    WriteIfChanged(props, $"<Project>\n  <PropertyGroup>\n    <BazelExecRoot Condition=\"'$(BazelExecRoot)' == ''\">{execRoot}</BazelExecRoot>\n    <BazelExternal Condition=\"'$(BazelExternal)' == ''\">{external}</BazelExternal>\n    <BaseOutputPath>{ide}bin/</BaseOutputPath>\n    <BaseIntermediateOutputPath>{ide}obj/</BaseIntermediateOutputPath>\n  </PropertyGroup>\n{built}</Project>\n", new UTF8Encoding(false));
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
                WriteIfChanged(solutionFile, solution, new UTF8Encoding(false));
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
            // A solution names each project by its file name within its folder, so each package gets a folder and
            // targets with the same name in two packages both fit.
            foreach (var package in projects.Distinct().GroupBy(p => p.Contains('/') ? p[..p.LastIndexOf('/')] : "").OrderBy(g => g.Key, StringComparer.Ordinal))
            {
                string indent = package.Key.Length > 0 ? "    " : "  ";
                if (package.Key.Length > 0)
                    sb.AppendLine($"  <Folder Name=\"/{SecurityElement.Escape(package.Key)}/\">");
                foreach (var project in package.OrderBy(p => p, StringComparer.Ordinal))
                    sb.AppendLine($"{indent}<Project Path=\"{SecurityElement.Escape(project)}\" />");
                if (package.Key.Length > 0)
                    sb.AppendLine("  </Folder>");
            }
            sb.AppendLine("</Solution>");
            return sb.ToString();
        }

        // MSBuild reads %XX as the character with that hex code, so these characters keep their literal meaning.
        // https://learn.microsoft.com/visualstudio/msbuild/msbuild-special-characters
        internal static string MsbuildEscape(string value)
        {
            var sb = new StringBuilder(value.Length);
            foreach (char c in value)
                sb.Append("%$@;'()".Contains(c) ? $"%{(int)c:X2}" : c.ToString());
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
            // An item value that MSBuild reads literally, so $, @, %, ; and the like in a path or name stay as they are.
            string M(string value) => X(MsbuildEscape(value));

            // Sources are in the workspace. Generated files are under the execution root and external files under
            // the output base, which obj/<name>/bazel.props names on this machine.
            string Source(string path) => M(Path.GetRelativePath(projectDir, Path.Combine(workspace, path)).Replace('\\', '/'));
            string ExecRoot(string path) => path.StartsWith("external/") ? "$(BazelExternal)" + M(path.Substring("external/".Length)) : "$(BazelExecRoot)" + M(path);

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
            sb.AppendLine($"    <Version>{X(project.GetProperty("version").GetString()!)}</Version>");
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
            if (project.GetProperty("enable_request_delegate_generator").GetBoolean())
                sb.AppendLine("    <EnableRequestDelegateGenerator>true</EnableRequestDelegateGenerator>");
            if (project.GetProperty("enable_configuration_binding_generator").GetBoolean())
                sb.AppendLine("    <EnableConfigurationBindingGenerator>true</EnableConfigurationBindingGenerator>");
            if (project.TryGetProperty("enforce_code_style_in_build", out var codeStyle) && codeStyle.GetBoolean())
                sb.AppendLine("    <EnforceCodeStyleInBuild>true</EnforceCodeStyleInBuild>");
            // The project compiles the assembly info Bazel generated.
            sb.AppendLine("    <GenerateAssemblyInfo>false</GenerateAssemblyInfo>");
            sb.AppendLine("    <GenerateTargetFrameworkAttribute>false</GenerateTargetFrameworkAttribute>");
            sb.AppendLine($"    <Nullable>{X(project.GetProperty("nullable").GetString()!)}</Nullable>");
            var razorSources = project.GetProperty("razor_sources").EnumerateArray()
                .Select(e => (Path: e.GetProperty("path").GetString()!, Link: e.GetProperty("target_path").GetString()!)).ToList();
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
            items.AddRange(Strings("sources").Select(p => $"<Compile Include=\"{Source(p)}\" />"));
            // The Web SDK takes .razor and .cshtml Content items as the inputs of its Razor source generator, even without
            // default items. Each keeps the path in its owner's package that Bazel compiles it as, which sets its namespace.
            string FilePath(string p) => p.StartsWith("bazel-out/") || p.StartsWith("external/") ? ExecRoot(p) : Source(p);
            string Razor((string Path, string Link) r) => $"<Content Include=\"{FilePath(r.Path)}\" Link=\"{M(r.Link)}\" />";
            items.AddRange(razorSources.Where(r => !r.Path.StartsWith("bazel-out/")).Select(Razor));
            // Resources keep the manifest names Bazel embeds them under. MSBuild puts Strings.fr.resx into the fr
            // satellite assembly the way Bazel does.
            var resources = project.GetProperty("resources").EnumerateArray()
                .Select(e => (Path: e.GetProperty("path").GetString()!, Name: e.GetProperty("logical_name").GetString()!)).ToList();
            string Resource((string Path, string Name) r) => $"<EmbeddedResource Include=\"{FilePath(r.Path)}\" LogicalName=\"{M(r.Name)}\" />";
            items.AddRange(resources.Where(r => !r.Path.StartsWith("bazel-out/")).Select(Resource));
            var additionalFiles = Strings("additional_files");
            var editorconfigFiles = Strings("editorconfig_files");
            items.AddRange(additionalFiles.Where(p => !p.StartsWith("bazel-out/")).Select(p => $"<AdditionalFiles Include=\"{FilePath(p)}\" />"));
            items.AddRange(editorconfigFiles.Where(p => !p.StartsWith("bazel-out/")).Select(p => $"<EditorConfigFiles Include=\"{FilePath(p)}\" />"));
            items.AddRange(Strings("usings").Select(u => $"<Using Include=\"{M(u)}\" />"));
            // The Web SDK already references ASP.NET Core.
            items.AddRange(Strings("framework_references")
                .Where(f => !(f == "Microsoft.AspNetCore.App" && sdk == "Microsoft.NET.Sdk.Web"))
                .Select(f => $"<FrameworkReference Include=\"{M(f)}\" />"));
            // Paths under bazel-out name the configuration, which holds the host CPU (k8, darwin_arm64, x64_windows),
            // so they go to obj/<name>/bazel.props with the output base and the project stays the same on every machine.
            var outputs = new List<string>();
            var aliases = project.GetProperty("reference_aliases").EnumerateObject().ToDictionary(p => p.Name, p => p.Value.GetString()!);
            foreach (var path in Strings("references"))
            {
                string file = Path.GetFileName(path);
                string assembly = file.EndsWith(".ref.dll") ? file[..^".ref.dll".Length] : Path.GetFileNameWithoutExtension(file);
                // The extern aliases reference_aliases gives it, as Aliases on a PackageReference or ProjectReference would.
                string alias = aliases.TryGetValue(path, out var a) ? $" Aliases=\"{M(a)}\"" : "";
                outputs.Add($"<Reference Include=\"{M(assembly)}\" HintPath=\"{ExecRoot(path)}\"{alias} />");
            }
            outputs.AddRange(Strings("generated_sources").Select(p => $"<Compile Include=\"{ExecRoot(p)}\" />"));
            outputs.AddRange(razorSources.Where(r => r.Path.StartsWith("bazel-out/")).Select(Razor));
            outputs.AddRange(resources.Where(r => r.Path.StartsWith("bazel-out/")).Select(Resource));
            outputs.AddRange(additionalFiles.Where(p => p.StartsWith("bazel-out/")).Select(p => $"<AdditionalFiles Include=\"{ExecRoot(p)}\" />"));
            outputs.AddRange(editorconfigFiles.Where(p => p.StartsWith("bazel-out/")).Select(p => $"<EditorConfigFiles Include=\"{ExecRoot(p)}\" />"));
            outputs.AddRange(Strings("analyzers").Select(p => $"<Analyzer Include=\"{ExecRoot(p)}\" />"));
            built = $"  <PropertyGroup>\n    <TargetRefPath>{ExecRoot(project.GetProperty("ref_assembly").GetString()!)}</TargetRefPath>\n  </PropertyGroup>\n"
                + (outputs.Count > 0 ? "  <ItemGroup>\n" + string.Concat(outputs.Select(o => "    " + o + "\n")) + "  </ItemGroup>\n" : "");
            if (items.Count > 0)
            {
                sb.AppendLine("  <ItemGroup>");
                foreach (var item in items)
                    sb.AppendLine("    " + item);
                sb.AppendLine("  </ItemGroup>");
            }
            sb.AppendLine($"  <Import Project=\"Sdk.targets\" Sdk=\"{X(sdk)}\" />");
            // MSBuild writes these to configProperties of the runtimeconfig.json, as Bazel does. They come after
            // Sdk.targets and replace the items it adds for the same names, so the values of the target win.
            var options = project.GetProperty("runtime_config_options").EnumerateObject().ToList();
            if (options.Count > 0)
            {
                sb.AppendLine("  <ItemGroup>");
                foreach (var o in options)
                {
                    sb.AppendLine($"    <RuntimeHostConfigurationOption Remove=\"{X(o.Name)}\" />");
                    sb.AppendLine($"    <RuntimeHostConfigurationOption Include=\"{X(o.Name)}\" Value=\"{X(o.Value.GetString()!)}\" />");
                }
                sb.AppendLine("  </ItemGroup>");
            }
            sb.AppendLine("</Project>");
            return sb.ToString();
        }

        private static int BootstrapLock(string workspace, string dotnet)
        {
            var references = PackageReferences(workspace, dotnet);
            if (references == null)
                return 1;
            var (packages, frameworks, packageFrameworks) = references.Value;
            if (WriteLock(workspace, dotnet, packages, frameworks, packageFrameworks) != 0)
                return 1;

            string propsFile = Path.Combine(workspace, "Directory.Packages.props");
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
                WriteIfChanged(propsFile, sb.ToString(), new UTF8Encoding(false));
                Console.WriteLine($"Bootstrapped: {propsFile}");
            }
            return 0;
        }

        // Explicit PackageReference versions of the workspace's projects as dotnet msbuild evaluates them, so
        // Directory.Build.props and Directory.Packages.props count, and the target frameworks they name.
        private static (SortedDictionary<string, string> Packages, SortedSet<string> Frameworks, Dictionary<string, HashSet<string>> PackageFrameworks)? PackageReferences(string workspace, string dotnet)
        {
            var packages = new SortedDictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            var frameworks = new SortedSet<string>(StringComparer.OrdinalIgnoreCase);
            var packageFrameworks = new Dictionary<string, HashSet<string>>(StringComparer.OrdinalIgnoreCase);
            var projects = CsprojFiles(workspace).ToList();
            EvaluateAll(dotnet, projects);
            foreach (var file in projects)
            {
                var eval = Evaluate(dotnet, file);
                if (eval == null)
                    return null;
                var (props, items) = eval.Value;
                var projectFrameworks = $"{Meta(props, "TargetFramework")};{Meta(props, "TargetFrameworks")}".Split(';', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries).Where(Supported).ToArray();
                var evaluations = new List<(JsonElement Items, string[] Frameworks)> { (items, projectFrameworks) };
                // An ItemGroup conditioned on TargetFramework only shows up in the inner builds of a multi-targeted project.
                if (Meta(props, "TargetFramework") == "")
                    foreach (var framework in Meta(props, "TargetFrameworks").Split(';', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries).Where(Supported))
                    {
                        var inner = Evaluate(dotnet, file, framework);
                        if (inner == null)
                            return null;
                        evaluations.Add((inner.Value.Items, new[] { framework }));
                    }
                foreach (var evaluation in evaluations)
                foreach (var item in PackageItems(evaluation.Items))
                {
                    var each = evaluation.Items;
                    string id = Meta(item, "Identity"), version = Meta(item, "Version");
                    // Central versions fill in PackageReferences that carry no Version, and VersionOverride replaces them.
                    if (version == "")
                        version = Items(each, "PackageVersion").Where(i => Is(Meta(i, "Identity"), id)).Select(i => Meta(i, "Version")).LastOrDefault() ?? "";
                    if (Meta(item, "VersionOverride") is { Length: > 0 } own)
                        version = own;
                    // The workspace gets one version of each package, so projects that differ take the highest.
                    if (version != "")
                    {
                        Raise(packages, id, version);
                        if (!packageFrameworks.TryGetValue(id, out var used))
                            packageFrameworks[id] = used = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
                        used.UnionWith(evaluation.Frameworks);
                    }
                }
                frameworks.UnionWith($"{Meta(props, "TargetFramework")};{Meta(props, "TargetFrameworks")}".Split(';', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries).Where(Supported));
            }
            return (packages, frameworks, packageFrameworks);
        }

        // The packages a lock file has as direct dependencies of any framework.
        private static IEnumerable<string> LockedDirect(string lockFile)
        {
            using var doc = JsonDocument.Parse(File.ReadAllText(lockFile));
            return doc.RootElement.TryGetProperty("dependencies", out var byFramework)
                ? byFramework.EnumerateObject().SelectMany(f => f.Value.EnumerateObject()).Where(p => Meta(p.Value, "type") == "Direct").Select(p => p.Name).ToList()
                : new List<string>();
        }

        private static IEnumerable<JsonElement> Items(JsonElement items, string name) =>
            items.TryGetProperty(name, out var v) ? v.EnumerateArray() : Enumerable.Empty<JsonElement>();
        // The SDK adds implicit PackageReferences itself, such as NETStandard.Library for netstandard2.0.
        private static IEnumerable<JsonElement> PackageItems(JsonElement items) =>
            Items(items, "PackageReference").Where(i => !Is(Meta(i, "IsImplicitlyDefined"), "true"));
        // A property or item metadata value, or "" when it's not set.
        private static string Meta(JsonElement element, string name) =>
            element.TryGetProperty(name, out var v) ? v.GetString() ?? "" : "";
        // The rules build .NET 5 and later, not netstandard, .NET Framework or an OS-specific framework like net10.0-windows.
        private static bool Supported(string framework) => Regex.IsMatch(framework, @"^net\d+\.\d+$", RegexOptions.IgnoreCase);
        // MSBuild compares values without case, and Visual Studio writes True.
        private static bool Is(string value, params string[] values) =>
            values.Any(v => string.Equals(value, v, StringComparison.OrdinalIgnoreCase));

        // Writes packages.lock.json at the workspace root when there is none or it lacks a package a project references.
        private static int WriteLock(string workspace, string dotnet, SortedDictionary<string, string> packages, SortedSet<string> frameworks, Dictionary<string, HashSet<string>> packageFrameworks)
        {
            string target = Path.Combine(workspace, "packages.lock.json");
            var missing = File.Exists(target) ? packages.Keys.Except(LockedDirect(target), StringComparer.OrdinalIgnoreCase).ToList() : null;
            if (missing is { Count: > 0 })
                Console.WriteLine($"packages.lock.json has no {string.Join(", ", missing)}, so sync restores it again.");
            if (missing is null or { Count: > 0 })
            {
                // Restore one project that references every package, so the workspace gets a single lock
                // file with real content hashes. It sits in the workspace so its NuGet.Config applies.
                string scratch = Path.Combine(workspace, ".bootstrap-lock");
                Directory.CreateDirectory(scratch);
                // Restore writes a scratch copy, so a failed restore never touches the workspace's lock file.
                string lockFile = Path.Combine(scratch, "packages.lock.json");
                try
                {
                    string project = Path.Combine(scratch, "BootstrapLock.csproj");
                    // One project restores the packages of all of them, so a version one project pins can sit below
                    // what another's package needs (NU1605). Each project alone restores fine, so take the higher
                    // version, as the project with that package does, and restore again.
                    bool perFramework = false;
                    for (int attempt = 0; ; attempt++)
                    {
                        // Restoring over the existing lock keeps the versions it already locks.
                        if (File.Exists(target))
                            File.Copy(target, lockFile, true);
                        File.WriteAllText(project, BootstrapProject(packages, frameworks, perFramework ? packageFrameworks : null), Encoding.UTF8);
                        var psi = new System.Diagnostics.ProcessStartInfo(dotnet) { WorkingDirectory = scratch, UseShellExecute = false, RedirectStandardOutput = true };
                        // The packages already include what Directory.Build props and targets add, so importing them again
                        // only duplicates those references and brings the repo's warnings as errors into this restore.
                        foreach (var arg in new[] { "restore", project, "--use-lock-file", "-p:NuGetLockFilePath=" + lockFile, "-p:ManagePackageVersionsCentrally=false", "-p:ImportDirectoryBuildProps=false", "-p:ImportDirectoryBuildTargets=false" })
                            psi.ArgumentList.Add(arg);
                        System.Diagnostics.Process proc;
                        try
                        {
                            proc = System.Diagnostics.Process.Start(psi)!;
                        }
                        catch (System.ComponentModel.Win32Exception e)
                        {
                            Console.Error.WriteLine($"--bootstrap-lock needs a .NET SDK to run dotnet restore. Run it with bazel run @rules_csharp//csharp:sync or put dotnet on PATH. ({e.Message})");
                            return 1;
                        }
                        string output;
                        using (proc)
                        {
                            output = proc.StandardOutput.ReadToEnd();
                            proc.WaitForExit();
                            if (proc.ExitCode == 0 && File.Exists(lockFile))
                            {
                                Console.Write(output);
                                break;
                            }
                        }
                        if (File.Exists(lockFile)) File.Delete(lockFile);
                        bool raised = false;
                        if (attempt < 10)
                        {
                            // The dependency chains NuGet prints under NU1605, which read the same in every language:
                            // BootstrapLock -> MSTest 4.0.1 -> Microsoft.NET.Test.Sdk (>= 18.0.0)
                            foreach (Match m in Regex.Matches(output, @"NU1605:\s+BootstrapLock(?: -> \S+ \S+)* -> (\S+) \(>= ([^,)\s]+)\)"))
                            {
                                string id = m.Groups[1].Value, higher = m.Groups[2].Value;
                                if (packages.TryGetValue(id, out var current) && CompareVersions(higher, current) > 0)
                                {
                                    Console.WriteLine($"Taking {id} {higher} instead of {current}, since another package needs it.");
                                    packages[id] = higher;
                                    raised = true;
                                }
                            }
                        }
                        // NU1202: a package only some of the workspace's frameworks use may not support the others.
                        // Restore each package for the frameworks of the projects that reference it. A package that
                        // its own project cannot use still fails.
                        if (attempt < 10 && !perFramework && frameworks.Count > 1 && output.Contains("NU1202") &&
                            packageFrameworks.Values.Any(used => used.Count > 0 && !frameworks.IsSubsetOf(used)))
                        {
                            perFramework = true;
                            raised = true;
                        }
                        if (!raised)
                        {
                            Console.Write(output);
                            Console.Error.WriteLine($"dotnet restore failed, so no packages.lock.json was written. Fix the errors above and run sync again.");
                            return 1;
                        }
                    }
                    if (!File.Exists(target) || !File.ReadAllBytes(target).AsSpan().SequenceEqual(File.ReadAllBytes(lockFile)))
                        File.Copy(lockFile, target, true);
                    Console.WriteLine($"Restored lockfile via dotnet restore: {target}");
                }
                finally
                {
                    Directory.Delete(scratch, true);
                }
            }
            return 0;
        }

        private static string BootstrapProject(SortedDictionary<string, string> packages, SortedSet<string> frameworks, Dictionary<string, HashSet<string>>? packageFrameworks)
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
            {
                string condition = "";
                if (packageFrameworks != null && packageFrameworks.TryGetValue(kvp.Key, out var used) &&
                    used.Count > 0 && !frameworks.IsSubsetOf(used))
                {
                    string filters = string.Join(" Or ", frameworks.Where(used.Contains).Select(f => $"'$(TargetFramework)' == '{f}'"));
                    condition = $" Condition=\"{filters}\"";
                }
                sb.AppendLine($"    <PackageReference Include=\"{kvp.Key}\" Version=\"{kvp.Value}\"{condition} />");
            }
            sb.AppendLine("  </ItemGroup>");
            sb.AppendLine("</Project>");
            return sb.ToString();
        }

        private static void Raise(SortedDictionary<string, string> packages, string id, string version)
        {
            if (!packages.TryGetValue(id, out var current) || CompareVersions(version, current) > 0)
                packages[id] = version;
        }

        // NuGet order for plain versions: numeric parts first, then a release above its prereleases. Anything that
        // isn't a plain version, like a range, compares as text.
        internal static int CompareVersions(string a, string b)
        {
            static (Version? Number, string Pre) Parse(string v)
            {
                int dash = v.IndexOf('-');
                string number = (dash < 0 ? v : v.Substring(0, dash)).Split('+')[0];
                return (Version.TryParse(number.Contains('.') ? number : number + ".0", out var parsed) ? parsed : null, dash < 0 ? "" : v.Substring(dash + 1));
            }
            var (na, pa) = Parse(a);
            var (nb, pb) = Parse(b);
            if (na == null || nb == null)
                return string.CompareOrdinal(a, b);
            int c = na.CompareTo(nb);
            if (c != 0)
                return c;
            if (pa == "" || pb == "")
                return (pa == "" ? 1 : 0) - (pb == "" ? 1 : 0);
            return string.Compare(pa, pb, StringComparison.OrdinalIgnoreCase);
        }

        // Project files under the workspace, minus the ones sync writes and anything in output or hidden directories.
        private static IEnumerable<string> CsprojFiles(string workspace) =>
            Walk(workspace, "*.csproj", skipHidden: true).Where(p => !p.EndsWith(".bazel.csproj")).OrderBy(p => p, StringComparer.Ordinal);

        // Files under root, never entering bin, obj or any symlinked directory, such as the bazel-* links into the output base.
        private static IEnumerable<string> Walk(string root, string pattern, bool skipHidden)
        {
            var pending = new Stack<string>();
            pending.Push(root);
            while (pending.Count > 0)
            {
                string dir = pending.Pop();
                foreach (var file in Directory.GetFiles(dir, pattern))
                    yield return file;
                foreach (var sub in Directory.GetDirectories(dir))
                {
                    string name = Path.GetFileName(sub);
                    if (!(name is "bin" or "obj" || name.StartsWith("bazel-") || skipHidden && name.StartsWith(".")
                          || File.GetAttributes(sub).HasFlag(FileAttributes.ReparsePoint)))
                        pending.Push(sub);
                }
            }
        }

        private static readonly string[] EvaluatedProperties =
            { "OutputType", "AssemblyName", "TargetFramework", "TargetFrameworks", "DefineConstants", "IsTestProject", "AllowUnsafeBlocks", "LangVersion", "GenerateDocumentationFile", "WarningLevel", "EnableDefaultCompileItems",
              "TreatWarningsAsErrors", "WarningsNotAsErrors", "NoWarn", "CheckForOverflowUnderflow", "PlatformTarget", "RuntimeIdentifier", "ImplicitUsings", "Nullable", "UsingMicrosoftNETSdkWeb", "UsingMicrosoftNETSdkWorker", "UsingMicrosoftNETSdkRazor",
              "EnableRequestDelegateGenerator", "EnableConfigurationBindingGenerator", "EnforceCodeStyleInBuild", "PublishTrimmed", "EnableAotAnalyzer", "EnableSingleFileAnalyzer", "EnableTrimAnalyzer", "GenerateAssemblyInfo", "GenerateProgramFile", "Version", "AssemblyVersion", "FileVersion", "InformationalVersion", "Company", "Product", "Copyright" };
        // Each turns off one generated attribute in dotnet build. generate_assembly_info turns them all off together.
        private static readonly string[] AssemblyInfoSwitches =
            { "GenerateAssemblyCompanyAttribute", "GenerateAssemblyConfigurationAttribute", "GenerateAssemblyTitleAttribute", "GenerateAssemblyProductAttribute",
              "GenerateAssemblyVersionAttribute", "GenerateAssemblyFileVersionAttribute", "GenerateAssemblyInformationalVersionAttribute" };
        private static readonly string[] EvaluatedItems =
            { "Compile", "ProjectReference", "PackageReference", "PackageVersion", "Reference", "FrameworkReference", "Using", "InternalsVisibleTo", "EmbeddedResource", "Content", "None", "AdditionalFiles", "EditorConfigFiles", "Protobuf" };
        // MSBuild default globs follow bazel-* convenience symlinks at the workspace root.
        private static bool IsBazelOutput(string rel) =>
            rel.IndexOf('/') is var slash && slash > 0 && rel.AsSpan(0, slash).StartsWith("bazel-");
        // Codes the SDK puts in NoWarn itself. compile always passes CS1701 and CS1702, and NU codes are for restore.
        private static bool ImplicitNoWarn(string code) =>
            code is "1701" or "1702" or "CS1701" or "CS1702" || code.StartsWith("NU", StringComparison.OrdinalIgnoreCase);
        // The namespaces implicit_usings adds for each sdk and framework, as csharp/private/quirks.bzl lists them. Other SDK usings,
        // such as the Windows Forms ones, stay in usings.
        private static HashSet<string> RuleImplicitUsings(string sdk, string framework)
        {
            var namespaces = new HashSet<string>(StringComparer.Ordinal)
                { "System", "System.Collections.Generic", "System.IO", "System.Linq", "System.Net.Http", "System.Threading", "System.Threading.Tasks" };
            if (sdk == "Microsoft.NET.Sdk.Web" || Regex.Match(framework, @"^net(\d+)\.") is { Success: true } m && int.Parse(m.Groups[1].Value) >= 11)
                namespaces.Add("System.Net.Http.Json");
            if (sdk == "Microsoft.NET.Sdk.Web")
                namespaces.UnionWith(new[] { "Microsoft.AspNetCore.Builder", "Microsoft.AspNetCore.Hosting", "Microsoft.AspNetCore.Http", "Microsoft.AspNetCore.Routing" });
            if (sdk is "Microsoft.NET.Sdk.Web" or "Microsoft.NET.Sdk.Worker")
                namespaces.UnionWith(new[] { "Microsoft.Extensions.Configuration", "Microsoft.Extensions.DependencyInjection", "Microsoft.Extensions.Hosting", "Microsoft.Extensions.Logging" });
            return namespaces;
        }
        private static readonly HashSet<string> TestPackages = new(StringComparer.OrdinalIgnoreCase) { "Microsoft.NET.Test.Sdk", "MSTest" };
        // Symbols the SDK defines for the configuration. The TFM symbols are added later in the build, so evaluation never shows them.
        private static readonly HashSet<string> ImplicitDefines = new(StringComparer.Ordinal) { "TRACE", "DEBUG", "RELEASE" };
        private static bool IsRazor(string path) => path.EndsWith(".razor", StringComparison.Ordinal) || path.EndsWith(".cshtml", StringComparison.Ordinal);

        // Writes a BUILD.bazel for each project as dotnet msbuild evaluates it, without restoring or building, into
        // packages that have no BUILD file yet. What has no attribute is reported for hand work.
        private static int FromCsproj(string workspace, string dotnet)
        {
            var projects = CsprojFiles(workspace).ToList();
            EvaluateAll(dotnet, projects);
            var labels = projects.ToDictionary(p => p, p => Label(workspace, p), StringComparer.Ordinal);
            // Any project can be a ProjectReference, such as a web app an integration test references, so a referenced one is public.
            var referenced = projects
                .SelectMany(p => EvaluateRaw(dotnet, p).Value is { } e ? Items(e.Items, "ProjectReference") : [])
                .Select(r => Path.GetFullPath(r.GetProperty("FullPath").GetString()!))
                .ToHashSet(StringComparer.Ordinal);
            var targets = new SortedDictionary<string, List<string>>(StringComparer.Ordinal);
            var projectDirs = projects.Select(p => Path.GetDirectoryName(p)!).ToHashSet(StringComparer.Ordinal);
            var exports = new SortedDictionary<string, SortedSet<string>>(StringComparer.Ordinal);
            int status = 0;
            // Package deps need a lock file and the nuget hub. The lock comes from the --bootstrap-lock restore,
            // and restore records the casing of each package id, which NuGet itself compares without case.
            var references = PackageReferences(workspace, dotnet);
            var canonicalIds = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            if (references != null && references.Value.Packages.Count > 0)
            {
                if (WriteLock(workspace, dotnet, references.Value.Packages, references.Value.Frameworks, references.Value.PackageFrameworks) != 0)
                    status = 1;
                string lockFile = Path.Combine(workspace, "packages.lock.json");
                if (File.Exists(lockFile))
                {
                    using var doc = JsonDocument.Parse(File.ReadAllText(lockFile));
                    if (doc.RootElement.TryGetProperty("dependencies", out var byFramework))
                        foreach (var framework in byFramework.EnumerateObject())
                            foreach (var package in framework.Value.EnumerateObject())
                                if (Meta(package.Value, "type") != "Project")
                                    canonicalIds.TryAdd(package.Name, package.Name);
                }
            }
            foreach (var project in projects)
            {
                string dir = Path.GetDirectoryName(project)!;
                // Reports use / on every OS, like Bazel labels.
                string where = Path.GetRelativePath(workspace, project).Replace('\\', '/');
                if (File.Exists(Path.Combine(dir, "BUILD")) || File.Exists(Path.Combine(dir, "BUILD.bazel")))
                {
                    Console.WriteLine($"Skipped {where}: its package already has a BUILD file.");
                    continue;
                }
                var eval = Evaluate(dotnet, project);
                if (eval == null)
                {
                    status = 1;
                    continue;
                }
                var (props, items) = eval.Value;
                // The outer build of a multi-targeted project has no Compile items, so evaluate the first framework the rules build.
                string multi = Meta(props, "TargetFramework") == "" ? Meta(props, "TargetFrameworks") : "";
                if (multi != "")
                {
                    var tfms = multi.Split(';', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries);
                    var inner = Evaluate(dotnet, project, tfms.FirstOrDefault(Supported) ?? tfms[0]);
                    if (inner == null)
                    {
                        status = 1;
                        continue;
                    }
                    (props, items) = inner.Value;
                }
                string P(string name) => Meta(props, name);
                bool PIs(string name, params string[] values) => Is(P(name), values);
                IEnumerable<JsonElement> I(string name) => Items(items, name);
                string Id(JsonElement item) => item.GetProperty("Identity").GetString()!;

                string name = Path.GetFileNameWithoutExtension(project);
                var packageRefs = PackageItems(items).Select(Id).ToList();
                // Test packages set IsTestProject in props that only a restore imports, so the packages mark tests too.
                bool test = PIs("IsTestProject", "true") || packageRefs.Any(p => TestPackages.Contains(p));
                string rule = test ? "csharp_test" : PIs("OutputType", "Exe", "WinExe") ? "csharp_binary" : "csharp_library";
                string sdk = PIs("UsingMicrosoftNETSdkWeb", "true") ? "Microsoft.NET.Sdk.Web" : PIs("UsingMicrosoftNETSdkWorker", "true") ? "Microsoft.NET.Sdk.Worker" : PIs("UsingMicrosoftNETSdkRazor", "true") ? "Microsoft.NET.Sdk.Razor" : "";

                var sb = new StringBuilder();
                Line(sb, $"{rule}(");
                Line(sb, $"    name = {Q(name)},");
                string Rel(JsonElement i) => Path.GetRelativePath(dir, i.GetProperty("FullPath").GetString()!).Replace('\\', '/');
                List<string> LocalFiles(IEnumerable<string> paths, bool linkOutside = false)
                {
                    var files = paths.Where(f => !IsBazelOutput(f)).Distinct(StringComparer.Ordinal).OrderBy(f => f, StringComparer.Ordinal).ToList();
                    var result = new List<string>();
                    foreach (var file in files)
                    {
                        if (!file.StartsWith("../"))
                        {
                            result.Add(file);
                            continue;
                        }
                        string full = Path.GetFullPath(Path.Combine(dir, file));
                        string inWorkspace = Path.GetRelativePath(workspace, full).Replace('\\', '/');
                        if (!linkOutside || inWorkspace == ".." || inWorkspace.StartsWith("../", StringComparison.Ordinal) || Path.IsPathRooted(inWorkspace))
                        {
                            Console.WriteLine($"{where}: {file} is outside the package, add it by hand.");
                            continue;
                        }
                        // A file belongs to the nearest package above it, which this run may write only later.
                        string packageDir = Path.GetDirectoryName(full)!;
                        string package = Path.GetRelativePath(workspace, packageDir).Replace('\\', '/');
                        while (package != "." && !projectDirs.Contains(packageDir) && !HasBuild(packageDir))
                        {
                            packageDir = Path.GetDirectoryName(packageDir)!;
                            package = Path.GetRelativePath(workspace, packageDir).Replace('\\', '/');
                        }
                        if (package == ".")
                        {
                            package = "";
                        }
                        string inPackage = Path.GetRelativePath(packageDir, full).Replace('\\', '/');
                        if (!exports.TryGetValue(packageDir, out var exported))
                            exports[packageDir] = exported = new SortedSet<string>(StringComparer.Ordinal);
                        exported.Add(inPackage);
                        result.Add($"//{package}:{inPackage}");
                    }
                    return result;
                }
                // The Web SDK compiles its .razor and .cshtml Content items with the Razor source generator, and so does srcs.
                var razor = sdk is "Microsoft.NET.Sdk.Web" or "Microsoft.NET.Sdk.Razor" ? I("Content").Select(Rel).Where(f => !IsBazelOutput(f) && IsRazor(f)).ToList() : new List<string>();
                var compile = LocalFiles(I("Compile").Select(Rel).Concat(razor), linkOutside: true);
                // Bazel fails on a glob pattern that matches nothing, so the glob names only the extensions the project has.
                var extensions = compile.Select(f => Path.GetExtension(f)).Distinct().OrderBy(e => e, StringComparer.Ordinal).ToArray();
                var globbed = Walk(dir, "*", skipHidden: false)
                    .Where(f => extensions.Contains(Path.GetExtension(f), StringComparer.Ordinal))
                    .Select(f => Path.GetRelativePath(dir, f).Replace('\\', '/'))
                    .OrderBy(f => f, StringComparer.Ordinal);
                var protobuf = I("Protobuf").Where(i => !Is(Meta(i, "ProtoCompile"), "false")).ToList();
                var protoFiles = LocalFiles(protobuf.Select(Rel));
                var projectSources = protoFiles.Count > 0 ? compile.Concat([":" + name + "_cs_proto"]).ToList() : compile;
                string generatedSources = protoFiles.Count > 0 ? " + [" + Q(":" + name + "_cs_proto") + "]" : "";
                Line(sb, !PIs("EnableDefaultCompileItems", "false") && compile.Count > 0 && compile.SequenceEqual(globbed)
                    ? $"    srcs = glob([{string.Join(", ", extensions.Select(e => Q("**/*" + e)))}], exclude = [\"bin/**\", \"obj/**\"]){generatedSources},"
                    : $"    srcs = {List(projectSources)},");
                if (test && PIs("GenerateProgramFile", "false"))
                    Line(sb, "    generate_program_file = False,");
                if (test)
                    Line(sb, "    target_type = \"library\",");
                if (P("AssemblyName") != name && P("AssemblyName") != "")
                    Line(sb, $"    output_assembly = {Q(P("AssemblyName"))},");
                // MSBuild compares frameworks case-insensitively, the rules by their lowercase names.
                string framework = P("TargetFramework").ToLowerInvariant();
                if (framework != "")
                    Line(sb, $"    target_framework = {Q(framework)},");
                if (multi != "")
                    Console.WriteLine($"{where} targets {multi}, wrote {framework} only.");
                var defines = P("DefineConstants").Split(';', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries).Where(d => !ImplicitDefines.Contains(d)).Distinct().ToList();
                if (defines.Count > 0)
                    Line(sb, $"    defines = {List(defines)},");
                if (PIs("AllowUnsafeBlocks", "true"))
                    Line(sb, "    allow_unsafe_blocks = True,");
                if (P("LangVersion") != "")
                    Line(sb, $"    langversion = {Q(P("LangVersion"))},");
                // MSBuild leaves nullable off when Nullable is unset, the rules default to enable.
                string nullable = P("Nullable") == "" ? "disable" : P("Nullable").ToLowerInvariant();
                if (nullable is not ("enable" or "disable" or "warnings" or "annotations"))
                    Console.WriteLine($"{where}: Nullable {P("Nullable")} is not enable, disable, warnings or annotations. Set nullable by hand.");
                else if (nullable != "enable")
                    Line(sb, $"    nullable = {Q(nullable)},");
                var noGenerated = AssemblyInfoSwitches.Where(sw => PIs(sw, "false")).ToList();
                bool assemblyInfo = !PIs("GenerateAssemblyInfo", "false") && noGenerated.Count == 0;
                if (!assemblyInfo)
                    Line(sb, "    generate_assembly_info = False,");
                if (PIs("GenerateDocumentationFile", "true"))
                    Line(sb, "    generate_documentation_file = True,");
                if (P("WarningLevel") != "")
                    Line(sb, $"    warning_level = {P("WarningLevel")},");
                if (PIs("TreatWarningsAsErrors", "true"))
                    Line(sb, "    warn_as_error = True,");
                var nowarn = P("NoWarn").Split(new[] { ';', ',' }, StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries).Where(c => !ImplicitNoWarn(c)).Distinct().ToList();
                if (nowarn.Count > 0)
                    Line(sb, $"    nowarn = {List(nowarn)},");
                var compilerOptions = new List<string>();
                if (PIs("CheckForOverflowUnderflow", "true"))
                    compilerOptions.Add("-checked+");
                if (PIs("TreatWarningsAsErrors", "true"))
                    foreach (var code in P("WarningsNotAsErrors").Split(new[] { ';', ',' }, StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)
                        .Where(c => !c.StartsWith("NU", StringComparison.OrdinalIgnoreCase)).Distinct())
                        compilerOptions.Add("-warnaserror-:" + code);
                // Microsoft.NET.RuntimeIdentifierInference.targets derives PlatformTarget from the RuntimeIdentifier.
                string platform = P("PlatformTarget");
                string rid = P("RuntimeIdentifier");
                if (platform == "" && rid != "")
                {
                    platform = new[] { "x86", "x64", "arm", "arm64" }
                        .FirstOrDefault(a => rid.EndsWith("-" + a, StringComparison.Ordinal) || rid.Contains("-" + a + "-", StringComparison.Ordinal)) ?? "anycpu";
                }
                if (platform != "")
                    compilerOptions.Add("-platform:" + platform.ToLowerInvariant());
                if (compilerOptions.Count > 0)
                    Line(sb, $"    additional_compiler_options = {List(compilerOptions)},");
                if (sdk != "")
                    Line(sb, $"    sdk = {Q(sdk)},");
                // The SDK turns these generators on for trimmed and AOT apps, and the Blazor WebAssembly SDK only the first.
                if (PIs("EnableRequestDelegateGenerator", "true"))
                    Line(sb, "    enable_request_delegate_generator = True,");
                if (PIs("EnableConfigurationBindingGenerator", "true"))
                    Line(sb, "    enable_configuration_binding_generator = True,");
                if (PIs("EnforceCodeStyleInBuild", "true"))
                    Line(sb, "    enforce_code_style_in_build = True,");
                // PublishAot turns on PublishTrimmed, and the SDK turns these on for trimmed, AOT and single-file apps and for
                // IsTrimmable and IsAotCompatible projects.
                if (PIs("PublishTrimmed", "true"))
                    Line(sb, "    publish_trimmed = True,");
                if (PIs("EnableAotAnalyzer", "true"))
                    Line(sb, "    enable_aot_analyzer = True,");
                if (PIs("EnableSingleFileAnalyzer", "true"))
                    Line(sb, "    enable_single_file_analyzer = True,");
                if (PIs("EnableTrimAnalyzer", "true"))
                    Line(sb, "    enable_trim_analyzer = True,");
                // MSBuild adds implicit usings only when ImplicitUsings is enable or true, the rules by default.
                if (!PIs("ImplicitUsings", "enable", "true"))
                    Line(sb, "    implicit_usings = False,");
                var friends = I("InternalsVisibleTo").Select(Id).ToList();
                if (friends.Count > 0)
                    Line(sb, $"    internals_visible_to = {List(friends)},");
                if (!PIs("GenerateAssemblyInfo", "false") && noGenerated.Count > 0)
                    Console.WriteLine($"{where}: {string.Join(", ", noGenerated)} false turns off every generated assembly attribute here, not just that one. Declare the others in a source by hand.");
                // generate_assembly_info writes the assembly name for company and product, the version attribute for the version and no copyright.
                string assembly = P("AssemblyName") == "" ? name : P("AssemblyName");
                if (assemblyInfo && P("Version") is not ("" or "1.0.0"))
                    Line(sb, $"    version = {Q(P("Version"))},");
                if (assemblyInfo)
                    foreach (var (property, generated) in new[] { ("AssemblyVersion", ""), ("FileVersion", ""), ("InformationalVersion", ""), ("Company", assembly), ("Product", assembly), ("Copyright", "") })
                        if (P(property) != "" && P(property) != generated)
                            Console.WriteLine($"{where}: {property} {P(property)} differs from the generated assembly info. Declare the assembly attributes in a source and set generate_assembly_info = False by hand.");
                if (framework != "" && !Supported(framework))
                    Console.WriteLine($"{where}: target framework {framework} is not supported, only net5.0 and later build. Change target_framework by hand.");
                // Content and None items that dotnet build copies next to the assembly at their own path are what content does.
                string Landing(JsonElement i) => (Meta(i, "TargetPath") is { Length: > 0 } tp ? tp : Meta(i, "Link") is { Length: > 0 } lk ? lk : Rel(i)).Replace('\\', '/');
                bool Copied(JsonElement i) => Is(Meta(i, "CopyToOutputDirectory"), "PreserveNewest", "Always", "IfDifferent") && !IsBazelOutput(Rel(i)) && !Rel(i).StartsWith("../") && Landing(i) == Rel(i);
                var copied = I("Content").Concat(I("None")).Where(i => !IsBazelOutput(Rel(i)) && !razor.Contains(Rel(i)) && Copied(i)).Select(Rel).Distinct().OrderBy(f => f, StringComparer.Ordinal).ToList();
                if (copied.Count > 0)
                    Line(sb, $"    content = {List(copied)},");
                bool CopiedElsewhere(JsonElement i) => Is(Meta(i, "CopyToOutputDirectory"), "PreserveNewest", "Always", "IfDifferent") && !IsBazelOutput(Rel(i)) && !Copied(i);
                foreach (var kind in new[] { "Content", "None" })
                    foreach (var item in I(kind).Where(CopiedElsewhere))
                        Console.WriteLine($"{where}: {kind} {Id(item).Replace('\\', '/')} is copied to another path, add it to copy_to_output by hand.");
                var additional = LocalFiles(I("AdditionalFiles").Select(Rel));
                if (additional.Count > 0)
                    Line(sb, $"    additional_files = {List(additional)},");
                // MSBuild discovers .editorconfig and .globalconfig in every directory above a source file.
                var editorconfigs = LocalFiles(I("EditorConfigFiles").Select(Rel), linkOutside: true);
                if (editorconfigs.Count > 0)
                    Line(sb, $"    editorconfig_files = {List(editorconfigs)},");
                foreach (var reference in I("Reference"))
                {
                    string hint = Meta(reference, "HintPath");
                    if (hint != "")
                        Console.WriteLine($"{where}: Reference {Id(reference)} ({hint.Replace('\\', '/')}) is a DLL reference. Add a csharp_import target by hand.");
                }
                foreach (var kind in new[] { "EmbeddedResource", "Content" })
                    foreach (var item in I(kind).Where(i => !IsBazelOutput(Rel(i)) && !razor.Contains(Rel(i)) && !copied.Contains(Rel(i)) && !CopiedElsewhere(i)))
                        Console.WriteLine(kind == "Content" && IsRazor(Id(item))
                            ? $"{where}: Content {Id(item).Replace('\\', '/')} is a Razor file, which builds only with sdk = \"Microsoft.NET.Sdk.Razor\" or \"Microsoft.NET.Sdk.Web\", so it was left out."
                            : $"{where}: {kind} {Id(item).Replace('\\', '/')} has no attribute here, add it to resources or content by hand.");
                var frameworks = I("FrameworkReference").Where(i => !Is(Meta(i, "IsImplicitlyDefined"), "true")).Select(Id).ToList();
                if (frameworks.Count > 0)
                    Line(sb, $"    framework_references = {List(frameworks)},");
                // usings takes plain namespaces only, and leaves out the ones implicit_usings already adds.
                var implicitUsings = PIs("ImplicitUsings", "enable", "true") ? RuleImplicitUsings(sdk, framework) : new HashSet<string>();
                var usings = new List<string>();
                foreach (var item in I("Using"))
                {
                    if (Is(Meta(item, "Static"), "true") || Meta(item, "Alias") != "")
                        Console.WriteLine($"{where}: Using {Id(item)} is {(Meta(item, "Alias") != "" ? "an Alias" : "Static")}, which usings can't take. Add a global using to a source file by hand.");
                    else if (!implicitUsings.Contains(Id(item)) && !usings.Contains(Id(item)))
                        usings.Add(Id(item));
                }
                if (usings.Count > 0)
                    Line(sb, $"    usings = {List(usings)},");
                // Other projects reference a library from their own packages, as ProjectReference allows.
                if (rule == "csharp_library" || referenced.Contains(project))
                    Line(sb, "    visibility = [\"//visibility:public\"],");
                var deps = new List<string>();
                foreach (var reference in I("ProjectReference"))
                {
                    string path = Path.GetFullPath(reference.GetProperty("FullPath").GetString()!);
                    if (labels.TryGetValue(path, out var label))
                        deps.Add(label);
                    else
                        Console.WriteLine($"{where}: no target for ProjectReference {Id(reference)}, add it by hand.");
                }
                deps.AddRange(packageRefs.Select(id => $"@nuget//:{canonicalIds.GetValueOrDefault(id, id)}"));
                // Grpc.Tools compiles Protobuf items into the project. Generate them in the optional proto module
                // for the project's srcs, so they compile into the same assembly.
                var protoTargets = new List<string>();
                if (protoFiles.Count > 0)
                {
                    var included = protobuf.Where(i => protoFiles.Contains(Rel(i))).ToList();
                    // Grpc.Tools generates both client and server code unless GrpcServices is None, as csharp_grpc_library does.
                    bool generateGrpc = !included.All(i => Is(Meta(i, "GrpcServices"), "None"));
                    foreach (var item in included)
                    {
                        string protoRoot = Meta(item, "ProtoRoot").Replace('\\', '/').TrimEnd('/');
                        if (protoRoot is not ("" or "."))
                            Console.WriteLine($"{where}: Protobuf {Id(item).Replace('\\', '/')} has ProtoRoot {protoRoot}, sync uses the project's directory. Set strip_import_prefix by hand.");
                        if (Is(Meta(item, "Access"), "Internal"))
                            Console.WriteLine($"{where}: Protobuf {Id(item).Replace('\\', '/')} has Access Internal, the generated code is public.");
                    }
                    var pg = new StringBuilder();
                    Line(pg, "proto_library(");
                    Line(pg, $"    name = {Q(name + "_proto")},");
                    Line(pg, $"    srcs = {List(protoFiles)},");
                    // dotnet build resolves proto imports from the project's directory.
                    if (Path.GetRelativePath(workspace, dir) != ".")
                        Line(pg, "    strip_import_prefix = \"\",");
                    Line(pg, ")");
                    protoTargets.Add(pg.ToString());
                    var pc = new StringBuilder();
                    Line(pc, "csharp_proto_sources(");
                    Line(pc, $"    name = {Q(name + "_cs_proto")},");
                    if (generateGrpc)
                        Line(pc, "    grpc = True,");
                    Line(pc, $"    proto = {Q(":" + name + "_proto")},");
                    Line(pc, ")");
                    protoTargets.Add(pc.ToString());
                }
                if (deps.Count > 0)
                    Line(sb, $"    deps = {List(deps.OrderBy(d => d, StringComparer.Ordinal).ToList())},");
                Line(sb, ")");
                if (!targets.TryGetValue(dir, out var list))
                    targets[dir] = list = new List<string>();
                list.AddRange(protoTargets);
                list.Add(sb.ToString());
            }

            foreach (var (packageDir, exported) in exports)
            {
                string export = $"exports_files({List(exported)})\n";
                if (targets.TryGetValue(packageDir, out var list))
                    list.Add(export);
                else if (Path.GetRelativePath(workspace, packageDir) == "." && !HasBuild(packageDir))
                    targets[packageDir] = new List<string> { export };
                else
                {
                    string existing = Path.Combine(packageDir, File.Exists(Path.Combine(packageDir, "BUILD.bazel")) ? "BUILD.bazel" : "BUILD");
                    Console.WriteLine($"{Path.GetRelativePath(workspace, existing).Replace('\\', '/')}: add {export.TrimEnd()} by hand to share these files with other projects.");
                }
            }

            foreach (var (dir, list) in targets)
            {
                var rules = new[] { "csharp_binary", "csharp_library", "csharp_test" }.Where(r => list.Any(t => t.StartsWith(r + "(")));
                var loads = new List<string>();
                if (list.Any(t => t.StartsWith("proto_library(")))
                    loads.Add("load(\"@protobuf//bazel:proto_library.bzl\", \"proto_library\")");
                if (rules.Any())
                    loads.Add($"load(\"@rules_csharp//csharp:defs.bzl\", {string.Join(", ", rules.Select(Q))})");
                var protoRules = new[] { "csharp_proto_sources" }.Where(r => list.Any(t => t.StartsWith(r + "("))).ToList();
                if (protoRules.Count > 0)
                    loads.Add($"load(\"@rules_csharp_proto//csharp:defs.bzl\", {string.Join(", ", protoRules.Select(Q))})");
                string text = loads.Count > 0 ? $"{string.Join("\n", loads)}\n\n{string.Join("\n", list)}" : string.Join("\n", list);
                string build = Path.Combine(dir, "BUILD.bazel");
                WriteIfChanged(build, text, new UTF8Encoding(false));
                Console.WriteLine($"Wrote {Path.GetRelativePath(workspace, build).Replace('\\', '/')}");
            }
            // MODULE.bazel is the user's, so its lines are only printed.
            if (references == null)
                return 1;
            if (references.Value.Packages.Count > 0)
            {
                string module = Path.Combine(workspace, "MODULE.bazel");
                if (!File.Exists(module) || !Regex.IsMatch(File.ReadAllText(module), @"\.from_lock\s*\("))
                {
                    Console.WriteLine("Some projects use NuGet packages. Add these lines to MODULE.bazel:");
                    Console.WriteLine();
                    Console.WriteLine("nuget = use_extension(\"@rules_csharp//csharp:extensions.bzl\", \"nuget\")");
                    Console.WriteLine("nuget.from_lock(packages_lock_json = \"//:packages.lock.json\")");
                    Console.WriteLine("use_repo(nuget, \"nuget\")");
                    if (!File.Exists(Path.Combine(workspace, "BUILD")) && !File.Exists(Path.Combine(workspace, "BUILD.bazel")))
                        Console.WriteLine("//:packages.lock.json also needs a BUILD.bazel at the workspace root, which can be empty.");
                }
            }
            if (targets.Values.Any(list => list.Any(t => t.StartsWith("proto_library("))))
            {
                string module = Path.Combine(workspace, "MODULE.bazel");
                string moduleText = File.Exists(module) ? File.ReadAllText(module) : "";
                var moduleDeps = new Dictionary<string, string>(StringComparer.Ordinal);
                foreach (Match call in Regex.Matches(moduleText, @"\bbazel_dep\s*\(([^)]*)\)"))
                {
                    string Arg(string arg) => Regex.Match(call.Groups[1].Value, $@"\b{arg}\s*=\s*[""']([^""']*)[""']").Groups[1].Value;
                    if (Arg("name") != "")
                        moduleDeps[Arg("name")] = Arg("version");
                }
                // rules_csharp_proto has the same releases as rules_csharp.
                string protoVersion = moduleDeps.TryGetValue("rules_csharp", out var v) && v != "" ? v : "0.0.0";
                var missingDeps = new List<string>();
                if (!moduleDeps.ContainsKey("rules_csharp_proto"))
                    missingDeps.Add($"bazel_dep(name = \"rules_csharp_proto\", version = {Q(protoVersion)})");
                if (!moduleDeps.ContainsKey("protobuf"))
                    missingDeps.Add("bazel_dep(name = \"protobuf\", version = \"33.4\")");
                if (missingDeps.Count > 0)
                {
                    Console.WriteLine("Some projects use Protobuf items. Add these lines to MODULE.bazel:");
                    Console.WriteLine();
                    foreach (var dep in missingDeps)
                        Console.WriteLine(dep);
                }
            }
            return status;
        }

        private static bool HasBuild(string dir) =>
            File.Exists(Path.Combine(dir, "BUILD")) || File.Exists(Path.Combine(dir, "BUILD.bazel"));

        private static string Label(string workspace, string project)
        {
            string package = Path.GetRelativePath(workspace, Path.GetDirectoryName(project)!).Replace('\\', '/');
            return $"//{(package == "." ? "" : package)}:{Path.GetFileNameWithoutExtension(project)}";
        }

        // The //csharp:dotnet launcher in sync's runfiles runs the toolchain's SDK, so projects evaluate with the
        // same SDK Bazel builds with. bazel run sets no runfiles variables, so they're set here for the launcher
        // to find the SDK in sync's runfiles. Outside bazel run there are no runfiles and dotnet comes from PATH.
        private static string ToolchainDotnet()
        {
            string? exe = Environment.ProcessPath;
            if (exe != null && Environment.GetEnvironmentVariable("RUNFILES_DIR") == null && Directory.Exists(exe + ".runfiles"))
                Environment.SetEnvironmentVariable("RUNFILES_DIR", exe + ".runfiles");
            if (exe != null && Environment.GetEnvironmentVariable("RUNFILES_MANIFEST_FILE") == null && File.Exists(exe + ".runfiles_manifest"))
                Environment.SetEnvironmentVariable("RUNFILES_MANIFEST_FILE", exe + ".runfiles_manifest");
            string? dotnet = null;
            try
            {
                string launcher = "rules_csharp/csharp/dotnet" + (OperatingSystem.IsWindows() ? ".bat" : "");
                dotnet = RulesCsharp.Runfiles.Runfiles.Create().Rlocation(launcher, typeof(CsprojSync).Assembly);
            }
            catch (InvalidOperationException)
            {
            }
            if (dotnet != null)
                return dotnet;
            Console.Error.WriteLine("No toolchain SDK in sync's runfiles, so projects evaluate with dotnet from PATH, which may differ from the SDK Bazel builds with. Run it with bazel run @rules_csharp//csharp:sync to match.");
            return "dotnet";
        }

        // FromCsproj and PackageReferences both read each project, so it's evaluated once.
        private static readonly ConcurrentDictionary<string, ((JsonElement Properties, JsonElement Items)? Value, string? Error)> Evaluated = new(StringComparer.Ordinal);

        private static void EvaluateAll(string dotnet, IReadOnlyList<string> projects)
        {
            if (projects.Count <= 1)
                return;
            // Evaluate independent projects concurrently while callers still iterate in sorted order for deterministic output.
            Parallel.ForEach(
                projects,
                new ParallelOptions { MaxDegreeOfParallelism = Math.Clamp(Environment.ProcessorCount, 1, 8) },
                project => EvaluateRaw(dotnet, project));
        }

        private static (JsonElement Properties, JsonElement Items)? Evaluate(string dotnet, string project, string framework = "")
        {
            var (value, error) = EvaluateRaw(dotnet, project, framework);
            if (value == null && error != null)
                Console.Error.WriteLine(error);
            return value;
        }

        private static ((JsonElement Properties, JsonElement Items)? Value, string? Error) EvaluateRaw(string dotnet, string project, string framework = "")
        {
            string key = framework == "" ? project : project + "|" + framework;
            return Evaluated.GetOrAdd(key, _ =>
            {
                var psi = new ProcessStartInfo(dotnet) { UseShellExecute = false, RedirectStandardOutput = true, WorkingDirectory = Path.GetDirectoryName(project)! };
                psi.ArgumentList.Add("msbuild");
                psi.ArgumentList.Add("-nr:false");
                psi.ArgumentList.Add(project);
                if (framework != "")
                    psi.ArgumentList.Add("-p:TargetFramework=" + framework);
                foreach (var p in EvaluatedProperties.Concat(AssemblyInfoSwitches))
                    psi.ArgumentList.Add($"-getProperty:{p}");
                foreach (var i in EvaluatedItems)
                    psi.ArgumentList.Add($"-getItem:{i}");
                try
                {
                    using var proc = Process.Start(psi)!;
                    string output = proc.StandardOutput.ReadToEnd();
                    proc.WaitForExit();
                    if (proc.ExitCode != 0)
                        return (null, $"dotnet msbuild could not evaluate {project}:\n{output}");
                    var root = JsonDocument.Parse(output).RootElement;
                    return ((root.GetProperty("Properties"), root.GetProperty("Items")), null);
                }
                catch (System.ComponentModel.Win32Exception e)
                {
                    return (null, $"--from-csproj needs a .NET SDK to evaluate projects. Run it with bazel run @rules_csharp//csharp:sync or put dotnet on PATH. ({e.Message})");
                }
            });
        }

        // Writes a file only when its bytes would change, so a rerun leaves unchanged files, their mtimes and inodes alone.
        private static void WriteIfChanged(string path, string text, Encoding encoding)
        {
            byte[] bytes = encoding.GetBytes(text);
            if (!File.Exists(path) || !File.ReadAllBytes(path).AsSpan().SequenceEqual(bytes))
                File.WriteAllBytes(path, bytes);
        }

        // BUILD files end lines with \n on every OS, as Bazel and buildifier write them.
        private static void Line(StringBuilder sb, string line) => sb.Append(line).Append('\n');

        private static string Q(string s) => "\"" + s.Replace("\\", "\\\\").Replace("\"", "\\\"") + "\"";
        private static string List(IReadOnlyCollection<string> values) =>
            values.Count == 1 ? $"[{Q(values.First())}]" : "[\n" + string.Concat(values.Select(v => $"        {Q(v)},\n")) + "    ]";

        private static string Normalize(string s) => s.Replace("\r\n", "\n").Trim();
    }
}
