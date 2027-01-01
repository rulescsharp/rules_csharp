using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Reflection.Metadata;
using System.Reflection.PortableExecutable;
using System.Resources;
using System.Runtime.Loader;
using System.Text;
using System.Xml.Linq;

namespace RulesCsharp.Tools
{
    public static class CscWorker
    {
        private static MethodInfo? _compilerEntryPoint;

        // csc Main builds a new analyzer loader per call, and a loader never frees what it loaded, so a persistent
        // worker grew a few MB per compile. Program.Run takes the loader, so the worker reuses loaders across compiles.
        private static MethodInfo? _compilerRun;
        private static ConstructorInfo? _analyzerLoaderCtor;
        private static MethodInfo? _nonLockingLoader;
        private static readonly HashSet<string> _rebuiltPaths = new();
        private static readonly List<(object Loader, Dictionary<string, string> Files, bool FromStream)> _analyzerLoaders = new();
        private static readonly Dictionary<string, (string? Name, string[] References)> _analyzerAssemblies = new();
        private static readonly Dictionary<string, string> _analyzerStamps = new();
        private static string? _cscDll;

        public static int Main(string[] args)
        {
            bool persistentWorker = false;
            string? roslynDir = null;
            var passthroughArgs = new List<string>();

            for (int i = 0; i < args.Length; i++)
            {
                if (args[i] == "--persistent_worker")
                {
                    persistentWorker = true;
                }
                else if (args[i].StartsWith("--roslyn-dir="))
                {
                    roslynDir = args[i].Substring("--roslyn-dir=".Length);
                }
                else if (args[i] == "--roslyn-dir" && i + 1 < args.Length)
                {
                    roslynDir = args[++i];
                }
                else
                {
                    passthroughArgs.Add(args[i]);
                }
            }

            InitRoslyn(roslynDir);

            if (persistentWorker)
            {
                int requestsHandled = RunWorkerLoop();
                if (requestsHandled == 0 && passthroughArgs.Count > 0)
                {
                    var (exitCode, output) = ExecuteCompilation(passthroughArgs.ToArray());
                    if (!string.IsNullOrEmpty(output))
                    {
                        Console.Error.Write(output);
                    }
                    return exitCode;
                }
                return 0;
            }
            else
            {
                var (exitCode, output) = ExecuteCompilation(passthroughArgs.ToArray());
                if (!string.IsNullOrEmpty(output))
                {
                    Console.Error.Write(output);
                }
                return exitCode;
            }
        }

        private static void InitRoslyn(string? explicitRoslynDir)
        {
            if (string.IsNullOrEmpty(explicitRoslynDir) || !Directory.Exists(explicitRoslynDir))
            {
                throw new InvalidOperationException($"Could not locate Roslyn bincore directory. Checked '{explicitRoslynDir}'.");
            }
            // AssemblyLoadContext only loads absolute paths, and Bazel passes execroot relative ones.
            string roslynDir = Path.GetFullPath(explicitRoslynDir);

            string csharpDll = Path.Combine(roslynDir, "Microsoft.CodeAnalysis.CSharp.dll");
            string cscDll = Path.Combine(roslynDir, "csc.dll");

            AssemblyLoadContext.Default.Resolving += (context, assemblyName) =>
            {
                string candidate = Path.Combine(roslynDir, assemblyName.Name + ".dll");
                if (File.Exists(candidate))
                {
                    return context.LoadFromAssemblyPath(candidate);
                }
                return null;
            };

            if (File.Exists(csharpDll))
            {
                AssemblyLoadContext.Default.LoadFromAssemblyPath(csharpDll);
            }

            if (!File.Exists(cscDll))
            {
                throw new FileNotFoundException($"csc.dll not found at '{cscDll}'");
            }

            var cscAssembly = AssemblyLoadContext.Default.LoadFromAssemblyPath(cscDll);
            _cscDll = cscDll;
            var programType = cscAssembly.GetType("Microsoft.CodeAnalysis.CSharp.CommandLine.Program")
                              ?? cscAssembly.EntryPoint?.DeclaringType;

            _compilerEntryPoint = programType?.GetMethod("Main", BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.Static)
                                 ?? cscAssembly.EntryPoint;

            if (_compilerEntryPoint == null)
            {
                throw new InvalidOperationException("Could not find compiler entry point in csc.dll");
            }

            // Run(args, clientDir, workingDir, sdkDir, [tempDir,] textWriter, analyzerLoader) is public on every SDK we
            // support. The loader type is internal, so fall back to Main when either is missing.
            foreach (var m in programType?.GetMethods(BindingFlags.Public | BindingFlags.Static) ?? Array.Empty<MethodInfo>())
            {
                var ps = m.GetParameters();
                if (m.Name == "Run" && (ps.Length == 6 || ps.Length == 7) && ps[0].ParameterType == typeof(string[])
                    && ps[ps.Length - 2].ParameterType == typeof(TextWriter) && ps[ps.Length - 1].ParameterType.Name == "IAnalyzerAssemblyLoader")
                {
                    var codeAnalysis = ps[ps.Length - 1].ParameterType.Assembly;
                    var loaderType = codeAnalysis.GetType("Microsoft.CodeAnalysis.DefaultAnalyzerAssemblyLoader")
                                     ?? codeAnalysis.GetType("Microsoft.CodeAnalysis.AnalyzerAssemblyLoader");
                    _analyzerLoaderCtor = loaderType is { IsAbstract: false }
                        ? loaderType.GetConstructor(BindingFlags.Instance | BindingFlags.Public | BindingFlags.NonPublic, null, Type.EmptyTypes, null)
                        : null;
                    // Only the shadow directory is passed, so an overload that needs anything more leaves the child csc in charge.
                    _nonLockingLoader = loaderType?.GetMethods(BindingFlags.Static | BindingFlags.Public | BindingFlags.NonPublic)
                        .FirstOrDefault(c => c.Name == "CreateNonLockingLoader" && c.GetParameters() is [{ ParameterType: var first }, .. var rest]
                                             && first == typeof(string) && rest.All(p => p.HasDefaultValue));
                    _compilerRun = _analyzerLoaderCtor != null ? m : null;
                    break;
                }
            }
            // csc Main registers this before it compiles, so code page encodings keep working on the Run path.
            Encoding.RegisterProvider(CodePagesEncodingProvider.Instance);
        }

        // A loader resolves an analyzer's dependency from any file it has seen under that assembly name, and keeps the
        // first copy it loaded. So a compile reuses a loader only when every name its analyzer files define maps to the
        // same files and stamps there, and the loader has nothing under a name they reference but the compile doesn't
        // pass. Then the compile resolves exactly what a fresh csc would. A loader is never dropped, since dropping it
        // frees nothing, and a new one is made only when no loader fits. A compile that passes a path rebuilt since this
        // worker first saw it uses only non-locking loaders.
        private static object? AnalyzerLoader(string[] compileArgs)
        {
            var stamps = new Dictionary<string, string>();
            var passed = new Dictionary<string, SortedSet<string>>(StringComparer.OrdinalIgnoreCase);
            var referenced = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            var rebuilt = false;
            foreach (var arg in compileArgs)
            {
                if (!arg.StartsWith("-analyzer:") && !arg.StartsWith("/analyzer:"))
                {
                    continue;
                }
                foreach (var path in arg.Substring("-analyzer:".Length).Split(',', ';'))
                {
                    var info = new FileInfo(path.Trim('"'));
                    var file = info.Exists ? $"{info.FullName}|{info.LastWriteTimeUtc.Ticks}:{info.Length}" : info.FullName + "|-";
                    if (_analyzerStamps.TryGetValue(info.FullName, out var seen) && seen != file)
                    {
                        if (_nonLockingLoader == null)
                        {
                            return null;
                        }
                        _rebuiltPaths.Add(info.FullName);
                    }
                    rebuilt |= _rebuiltPaths.Contains(info.FullName);
                    stamps[info.FullName] = file;
                    if (!_analyzerAssemblies.TryGetValue(file, out var assembly))
                    {
                        assembly = ReadAssemblyNames(info);
                        _analyzerAssemblies[file] = assembly;
                    }
                    // A file that isn't an assembly gets its path as its name, so it never matches another file.
                    var name = assembly.Name ?? file;
                    if (!passed.TryGetValue(name, out var files))
                    {
                        passed[name] = files = new SortedSet<string>(StringComparer.Ordinal);
                    }
                    files.Add(file);
                    referenced.UnionWith(assembly.References);
                }
            }
            var wanted = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            foreach (var (name, files) in passed)
            {
                wanted[name] = string.Join("\n", files);
            }
            referenced.ExceptWith(wanted.Keys);
            foreach (var (path, file) in stamps)
            {
                _analyzerStamps[path] = file;
            }

            foreach (var (loader, files, fromStream) in _analyzerLoaders)
            {
                var fits = fromStream || !rebuilt;
                foreach (var (name, file) in wanted)
                {
                    if (files.TryGetValue(name, out var held) && held != file)
                    {
                        fits = false;
                        break;
                    }
                }
                if (fits && !referenced.Overlaps(files.Keys))
                {
                    foreach (var (name, file) in wanted)
                    {
                        files[name] = file;
                    }
                    return loader;
                }
            }
            var created = rebuilt ? NonLockingLoader() : _analyzerLoaderCtor!.Invoke(null);
            if (created == null)
            {
                return null;
            }
            _analyzerLoaders.Add((created, wanted, rebuilt));
            return created;
        }

        // A path-based loader gets the image the runtime first mapped from a path, so a compile that passes an analyzer
        // rebuilt at a path this worker already loaded uses Roslyn's non-locking loader, as VBCSCompiler does. It reads
        // analyzers from a stream, or from a shadow copy under the given directory on Windows. Path-based loaders stay
        // the default since they share mapped images across loaders and keep the worker small.
        // If Roslyn can't make one, such as on a shadow directory error, this and later compiles with a rebuilt analyzer
        // run in a fresh csc instead of failing until the worker restarts.
        private static object? NonLockingLoader()
        {
            if (_nonLockingLoader == null)
            {
                return null;
            }
            var ps = _nonLockingLoader.GetParameters();
            var args = new object?[ps.Length];
            // One shared directory, so Roslyn clears shadow copies that earlier workers left behind.
            args[0] = Path.Combine(Path.GetTempPath(), "CscWorker", "AnalyzerAssemblyLoader");
            Array.Fill(args, Type.Missing, 1, ps.Length - 1);
            try
            {
                return _nonLockingLoader.Invoke(null, args);
            }
            catch (Exception)
            {
                _nonLockingLoader = null;
                return null;
            }
        }

        private static (string? Name, string[] References) ReadAssemblyNames(FileInfo info)
        {
            try
            {
                using var stream = info.OpenRead();
                using var pe = new PEReader(stream);
                var metadata = pe.GetMetadataReader();
                if (!metadata.IsAssembly)
                {
                    return (null, Array.Empty<string>());
                }
                var references = new List<string>();
                foreach (var handle in metadata.AssemblyReferences)
                {
                    references.Add(metadata.GetString(metadata.GetAssemblyReference(handle).Name));
                }
                return (metadata.GetString(metadata.GetAssemblyDefinition().Name), references.ToArray());
            }
            catch (Exception e) when (e is IOException or UnauthorizedAccessException or BadImageFormatException or InvalidOperationException)
            {
                return (null, Array.Empty<string>());
            }
        }

        private static int RunWorkerLoop()
        {
            var stdin = Console.OpenStandardInput();
            var stdout = Console.OpenStandardOutput();
            int count = 0;

            while (true)
            {
                byte[]? frame = ReadVarintDelimited(stdin);
                if (frame == null)
                {
                    break; // EOF
                }

                count++;
                var request = ParseWorkRequest(frame);
                var (exitCode, output) = ExecuteCompilation(request.Arguments.ToArray());
                SendWorkResponse(stdout, request.RequestId, exitCode, output);
            }

            return count;
        }

        private static (int exitCode, string output) ExecuteCompilation(string[] compileArgs)
        {
            if (_compilerEntryPoint == null)
            {
                return (1, "Compiler entry point not initialized.");
            }

            string? scratchDir = null;
            try
            {
                compileArgs = PreprocessArgs(compileArgs, ref scratchDir);
                return compileArgs.Any(IsRazorGenerator) && compileArgs.Any(IsRazorFile) ? CompileRazor(compileArgs) : Compile(compileArgs);
            }
            catch (InvalidDataException ex)
            {
                return (1, "error: " + ex.Message + Environment.NewLine);
            }
            finally
            {
                if (scratchDir != null && Directory.Exists(scratchDir))
                {
                    Directory.Delete(scratchDir, true);
                }
            }
        }

        private static (int exitCode, string output) Compile(string[] compileArgs)
        {
            var prevOut = Console.Out;
            var prevErr = Console.Error;
            using var sw = new StringWriter();

            try
            {
                Console.SetOut(sw);
                Console.SetError(sw);

                object? result;
                if (_compilerRun != null)
                {
                    // Main's own values: clientDir is the app directory, so no csc.rsp is picked up, and sdkDir is null on .NET.
                    var runArgs = new List<object?> { compileArgs, AppContext.BaseDirectory, Directory.GetCurrentDirectory(), null };
                    if (_compilerRun.GetParameters().Length == 7)
                    {
                        runArgs.Add(Path.GetTempPath());
                    }
                    // Console.Out, as Main passes, since -utf8output refuses any other writer.
                    runArgs.Add(Console.Out);
                    var loader = AnalyzerLoader(compileArgs);
                    if (loader == null)
                    {
                        return CompileInChild(compileArgs);
                    }
                    runArgs.Add(loader);
                    result = _compilerRun.Invoke(null, runArgs.ToArray());
                }
                else
                {
                    result = _compilerEntryPoint!.Invoke(null, new object[] { compileArgs });
                }
                int exitCode = result is int code ? code : 0;
                return (exitCode, sw.ToString());
            }
            catch (TargetInvocationException tie)
            {
                return (1, tie.InnerException?.ToString() ?? tie.ToString());
            }
            catch (Exception ex)
            {
                return (1, ex.ToString());
            }
            finally
            {
                Console.SetOut(prevOut);
                Console.SetError(prevErr);
            }
        }

        private static bool IsRazorGenerator(string arg) =>
            arg.StartsWith("-analyzer:") && arg.Replace('\\', '/').Contains("/Sdks/Microsoft.NET.Sdk.Razor/source-generators/");

        // With no Razor files the generator writes nothing, so those compiles take one pass.
        private static bool IsRazorFile(string arg) =>
            arg.StartsWith("-additionalfile:") && (arg.EndsWith(".razor") || arg.EndsWith(".cshtml"));

        // The Razor generator writes each .razor and .cshtml file's absolute path into its code, and csc embeds that
        // code in the pdb, where -pathmap doesn't reach. So generate it first, map the paths like -pathmap does, and
        // compile the mapped code as plain sources, which keeps the dll and pdb the same in any execroot. Both passes
        // run the other generators too, since the sources need their output to compile.
        private static (int exitCode, string output) CompileRazor(string[] compileArgs)
        {
            string outPath = compileArgs.Last(a => a.StartsWith("-out:")).Substring(5);
            string genDir = outPath + ".razor";
            try
            {
                // csc writes generated files only into an existing directory.
                Directory.CreateDirectory(genDir);
                var generate = compileArgs
                    .Where(a => !(a.StartsWith("-out:") || a.StartsWith("-refout:") || a.StartsWith("-doc:")))
                    .Concat(new[] { "-refonly", "-debug-", "-out:" + Path.Combine(genDir, "ref.dll"), "-generatedfilesout:" + genDir })
                    .ToArray();
                var (exitCode, output) = Compile(generate);
                if (exitCode != 0)
                {
                    return (exitCode, output);
                }
                // Only the generator's own diagnostics, since the compile below reports the rest.
                var razorOutput = string.Concat(output.Split('\n').Where(l => l.Contains(" RZ")).Select(l => l.TrimEnd('\r') + Environment.NewLine));

                string cwd = Directory.GetCurrentDirectory() + Path.DirectorySeparatorChar;
                var sources = new List<string>();
                foreach (var dll in compileArgs.Where(IsRazorGenerator))
                {
                    string dir = Path.Combine(genDir, Path.GetFileNameWithoutExtension(dll.Substring(10)));
                    if (!Directory.Exists(dir))
                    {
                        continue;
                    }
                    foreach (var file in Directory.GetFiles(dir, "*.cs", SearchOption.AllDirectories).OrderBy(f => f, StringComparer.Ordinal))
                    {
                        File.WriteAllText(file, File.ReadAllText(file).Replace(cwd, "/_/"));
                        sources.Add(file);
                    }
                }
                var compile = compileArgs.Where(a => !IsRazorGenerator(a)).Concat(sources).Concat(sources.Select(f => "-embed:" + f)).ToArray();
                (exitCode, output) = Compile(compile);
                return (exitCode, razorOutput + output);
            }
            finally
            {
                if (Directory.Exists(genDir))
                {
                    Directory.Delete(genDir, true);
                }
            }
        }

        // Only for a Roslyn without CreateNonLockingLoader: the runtime hands back the image it first loaded from a path,
        // so a compile that passes an analyzer rebuilt at a path this worker already loaded runs in a fresh csc.
        private static (int exitCode, string output) CompileInChild(string[] compileArgs)
        {
            var rsp = Path.GetTempFileName();
            try
            {
                // One argument per line, as in the param file Bazel writes for a compile without the worker.
                File.WriteAllLines(rsp, compileArgs);
                var start = new ProcessStartInfo(Environment.ProcessPath!)
                {
                    // -noconfig as Run does, which skips the csc.rsp next to csc.dll. It only works outside a response file.
                    ArgumentList = { "exec", _cscDll!, "-noconfig", "@" + rsp },
                    // Stdin carries the WorkRequest stream, which the child must not read.
                    RedirectStandardInput = true,
                    RedirectStandardOutput = true,
                    RedirectStandardError = true,
                    UseShellExecute = false,
                };
                using var process = Process.Start(start)!;
                process.StandardInput.Close();
                var error = process.StandardError.ReadToEndAsync();
                var output = process.StandardOutput.ReadToEnd() + error.Result;
                process.WaitForExit();
                return (process.ExitCode, output);
            }
            finally
            {
                File.Delete(rsp);
            }
        }

        private static string[] PreprocessArgs(string[] compileArgs, ref string? scratchDir)
        {
            // The worker gets the param file already split into arguments. A plain process gets @file, one argument per
            // line, which csc would split again on spaces.
            var expanded = new List<string>(compileArgs.Length);
            foreach (var arg in compileArgs)
            {
                if (arg.StartsWith("@") && File.Exists(arg.Substring(1)))
                {
                    expanded.AddRange(File.ReadAllLines(arg.Substring(1)));
                }
                else
                {
                    expanded.Add(arg);
                }
            }

            // dotnet build gives the Razor generator each file's TargetPath in a global config section under the file's
            // absolute path, which only exists where the compile runs. Add those sections to the build properties here.
            var razorConfig = expanded.FirstOrDefault(a => a.StartsWith("--razor-config=", StringComparison.Ordinal));
            if (razorConfig != null)
            {
                var configPath = razorConfig.Substring("--razor-config=".Length);
                var config = new StringBuilder(File.ReadAllText(configPath));
                for (int i = 1; i < expanded.Count; i++)
                {
                    if (expanded[i].StartsWith("--razor-target-path=", StringComparison.Ordinal))
                    {
                        var file = Path.GetFullPath(expanded[i - 1].Substring("-additionalfile:".Length)).Replace('\\', '/');
                        config.Append($"\n[{file}]\nbuild_metadata.AdditionalFiles.TargetPath = {expanded[i].Substring("--razor-target-path=".Length)}\nbuild_metadata.AdditionalFiles.CssScope =\n");
                    }
                }
                scratchDir ??= Path.Combine(OutputDir(expanded), "_csc_" + Path.GetRandomFileName());
                Directory.CreateDirectory(scratchDir);
                var expandedConfig = Path.Combine(scratchDir, Path.GetFileName(configPath)).Replace('\\', '/');
                File.WriteAllText(expandedConfig, config.ToString());
                expanded = expanded
                    .Where(a => !a.StartsWith("--razor-target-path=", StringComparison.Ordinal))
                    .Select(a => a == razorConfig ? "-analyzerconfig:" + expandedConfig : a)
                    .ToList();
            }

            var processed = new List<string>(expanded.Count);
            foreach (var arg in expanded)
            {
                if (arg.StartsWith("-resource:") || arg.StartsWith("/resource:"))
                {
                    string prefix = arg.Substring(0, 10);
                    string spec = arg.Substring(10);
                    string[] parts = spec.Split(',', 2);
                    string resPath = parts[0];
                    string? logicalName = parts.Length > 1 ? parts[1] : null;

                    if (resPath.EndsWith(".resx", StringComparison.OrdinalIgnoreCase) && File.Exists(resPath))
                    {
                        // Compile next to the outputs, never next to the input, which may sit in the source tree.
                        // One directory per resource, so two Strings.resx in different packages don't collide.
                        scratchDir ??= Path.Combine(OutputDir(expanded), "_csc_" + Path.GetRandomFileName());
                        string compiledPath = CompileResx(resPath, Path.Combine(scratchDir, processed.Count.ToString())).Replace('\\', '/');
                        if (!string.IsNullOrEmpty(logicalName))
                        {
                            processed.Add($"{prefix}{compiledPath},{logicalName}");
                        }
                        else
                        {
                            processed.Add($"{prefix}{compiledPath}");
                        }
                        continue;
                    }
                }
                processed.Add(arg);
            }
            // The SDK doesn't compile the application parts file when it found no application parts.
            foreach (var optional in expanded.Where(a => a.StartsWith("--optional-source=", StringComparison.Ordinal)))
            {
                processed.Remove(optional);
                var path = optional.Substring("--optional-source=".Length);
                if (File.Exists(path) && new FileInfo(path).Length == 0)
                    processed.RemoveAll(a => a == path);
            }

            // csc applies -pathmap to the absolute paths it resolves, so `.` never matches. Map the real execroot or sandbox root.
            processed.Add($"-pathmap:{Directory.GetCurrentDirectory()}=/_/");
            return processed.ToArray();
        }

        private static string OutputDir(List<string> args)
        {
            foreach (var arg in args)
            {
                if (arg.StartsWith("-out:"))
                {
                    return Path.GetDirectoryName(arg.Substring(5)) ?? ".";
                }
            }
            return ".";
        }

        private static string CompileResx(string resxPath, string outDir)
        {
            Directory.CreateDirectory(outDir);
            string outPath = Path.Combine(outDir, Path.GetFileNameWithoutExtension(resxPath) + ".resources");
            XDocument doc;
            try
            {
                doc = XDocument.Load(resxPath);
            }
            catch (System.Xml.XmlException ex)
            {
                throw new InvalidDataException($"{resxPath}: {ex.Message}");
            }
            using var stream = File.Create(outPath);
            using var rw = new ResourceWriter(stream);
            foreach (var el in doc.Root?.Elements("data") ?? Array.Empty<XElement>())
            {
                string name = (string?)el.Attribute("name") ?? "";
                if (el.Attribute("type") != null || el.Attribute("mimetype") != null)
                {
                    throw new InvalidDataException($"{resxPath}: entry '{name}' is not a string. Only string entries are supported in .resx resources.");
                }
                rw.AddResource(name, (string?)el.Element("value") ?? "");
            }
            rw.Generate();
            return outPath;
        }

        private class WorkRequest
        {
            public int RequestId { get; set; }
            public List<string> Arguments { get; } = new List<string>();
        }

        private static WorkRequest ParseWorkRequest(byte[] bytes)
        {
            var req = new WorkRequest();
            int pos = 0;

            while (pos < bytes.Length)
            {
                ulong tag = ReadVarint(bytes, ref pos);
                uint fieldNumber = (uint)(tag >> 3);
                uint wireType = (uint)(tag & 0x07);

                if (fieldNumber == 1 && wireType == 2) // arguments (string)
                {
                    ulong len = ReadVarint(bytes, ref pos);
                    string arg = Encoding.UTF8.GetString(bytes, pos, (int)len);
                    pos += (int)len;
                    req.Arguments.Add(arg);
                }
                else if (fieldNumber == 3 && wireType == 0) // request_id (varint)
                {
                    req.RequestId = (int)ReadVarint(bytes, ref pos);
                }
                else if (wireType == 0) // varint
                {
                    ReadVarint(bytes, ref pos);
                }
                else if (wireType == 2) // length-delimited
                {
                    ulong len = ReadVarint(bytes, ref pos);
                    pos += (int)len;
                }
                else if (wireType == 1) // 64-bit
                {
                    pos += 8;
                }
                else if (wireType == 5) // 32-bit
                {
                    pos += 4;
                }
                else
                {
                    break;
                }
            }

            return req;
        }

        private static void SendWorkResponse(Stream stream, int requestId, int exitCode, string output)
        {
            using var ms = new MemoryStream();

            // Field 1: exit_code (wire tag 0x08, varint)
            ms.WriteByte(0x08);
            WriteVarint(ms, (ulong)(uint)exitCode);

            // Field 2: output (wire tag 0x12, length-delimited string)
            if (!string.IsNullOrEmpty(output))
            {
                byte[] outBytes = Encoding.UTF8.GetBytes(output);
                ms.WriteByte(0x12);
                WriteVarint(ms, (ulong)outBytes.Length);
                ms.Write(outBytes, 0, outBytes.Length);
            }

            // Field 3: request_id (wire tag 0x18, varint)
            if (requestId != 0)
            {
                ms.WriteByte(0x18);
                WriteVarint(ms, (ulong)(uint)requestId);
            }

            byte[] payload = ms.ToArray();

            WriteVarint(stream, (ulong)payload.Length);
            stream.Write(payload, 0, payload.Length);
            stream.Flush();
        }

        private static byte[]? ReadVarintDelimited(Stream stream)
        {
            int length = 0;
            int shift = 0;

            while (true)
            {
                int b = stream.ReadByte();
                if (b == -1)
                {
                    if (shift == 0) return null;
                    throw new EndOfStreamException("Unexpected EOF while reading varint length");
                }

                length |= (b & 0x7F) << shift;
                if ((b & 0x80) == 0) break;
                shift += 7;
            }

            byte[] buffer = new byte[length];
            int totalRead = 0;
            while (totalRead < length)
            {
                int read = stream.Read(buffer, totalRead, length - totalRead);
                if (read <= 0) throw new EndOfStreamException("Unexpected EOF reading frame data");
                totalRead += read;
            }

            return buffer;
        }

        private static ulong ReadVarint(byte[] bytes, ref int pos)
        {
            ulong result = 0;
            int shift = 0;

            while (pos < bytes.Length)
            {
                byte b = bytes[pos++];
                result |= (ulong)(b & 0x7F) << shift;
                if ((b & 0x80) == 0) break;
                shift += 7;
            }

            return result;
        }

        private static void WriteVarint(Stream stream, ulong value)
        {
            while (value >= 0x80)
            {
                stream.WriteByte((byte)((value & 0x7F) | 0x80));
                value >>= 7;
            }
            stream.WriteByte((byte)value);
        }
    }
}
