using System;
using System.Collections.Generic;
using System.IO;
using System.Reflection;
using System.Resources;
using System.Runtime.Loader;
using System.Text;
using System.Xml.Linq;

namespace RulesCsharp.Tools
{
    public static class CscWorker
    {
        private static MethodInfo? _compilerEntryPoint;

        // csc Main builds a new analyzer loader per call, and loaded analyzers are never freed, so a persistent
        // worker grew a few MB per compile. Program.Run takes the loader, so the worker keeps them, as VBCSCompiler does.
        private static MethodInfo? _compilerRun;
        private static ConstructorInfo? _analyzerLoaderCtor;
        private const int MaxAnalyzerLoaders = 8;
        private static readonly LinkedList<(string Key, object Loader)> _analyzerLoaders = new LinkedList<(string, object)>();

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
                    _compilerRun = _analyzerLoaderCtor != null ? m : null;
                    break;
                }
            }
            // csc Main registers this before it compiles, so code page encodings keep working on the Run path.
            Encoding.RegisterProvider(CodePagesEncodingProvider.Instance);
        }

        // A loader binds each assembly identity to the first path it saw, so two requests that bring the same identity
        // from different paths must not share one. Key loaders on the request's analyzer paths and their stamps, which
        // also gives a new loader when a file changed on disk, and keep the few most recently used.
        private static object AnalyzerLoader(string[] compileArgs)
        {
            var paths = new List<string>();
            foreach (var arg in compileArgs)
            {
                if (!arg.StartsWith("-analyzer:") && !arg.StartsWith("/analyzer:"))
                {
                    continue;
                }
                foreach (var path in arg.Substring("-analyzer:".Length).Split(',', ';'))
                {
                    var info = new FileInfo(path.Trim('"'));
                    var stamp = info.Exists ? $"{info.LastWriteTimeUtc.Ticks}:{info.Length}" : "-";
                    paths.Add($"{info.FullName}|{stamp}");
                }
            }
            paths.Sort(StringComparer.Ordinal);
            var key = string.Join("\n", paths);

            for (var node = _analyzerLoaders.First; node != null; node = node.Next)
            {
                if (node.Value.Key == key)
                {
                    _analyzerLoaders.Remove(node);
                    _analyzerLoaders.AddFirst(node);
                    return node.Value.Loader;
                }
            }
            if (_analyzerLoaders.Count == MaxAnalyzerLoaders)
            {
                (_analyzerLoaders.Last!.Value.Loader as IDisposable)?.Dispose();
                _analyzerLoaders.RemoveLast();
            }
            var loader = _analyzerLoaderCtor!.Invoke(null);
            _analyzerLoaders.AddFirst((key, loader));
            return loader;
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

            string? resxDir = null;
            try
            {
                compileArgs = PreprocessArgs(compileArgs, ref resxDir);
                return Compile(compileArgs);
            }
            catch (InvalidDataException ex)
            {
                return (1, "error: " + ex.Message + Environment.NewLine);
            }
            finally
            {
                if (resxDir != null && Directory.Exists(resxDir))
                {
                    Directory.Delete(resxDir, true);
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
                    runArgs.Add(AnalyzerLoader(compileArgs));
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

        private static string[] PreprocessArgs(string[] compileArgs, ref string? resxDir)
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
                        resxDir ??= Path.Combine(OutputDir(expanded), "_resx_" + Path.GetRandomFileName());
                        string compiledPath = CompileResx(resPath, Path.Combine(resxDir, processed.Count.ToString())).Replace('\\', '/');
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
            DropLowerDuplicates(processed, "reference:");
            DropLowerDuplicates(processed, "analyzer:");
            // csc applies -pathmap to the absolute paths it resolves, so `.` never matches. Map the real execroot or sandbox root.
            processed.Add($"-pathmap:{Directory.GetCurrentDirectory()}=/_/");
            return processed.ToArray();
        }

        // Like ResolvePackageFileConflicts in dotnet build, which runs over references and analyzers, when two dlls
        // share a file name only the higher assembly version is passed. A tie keeps the first, which is the
        // framework's or the targeting pack's. Aliased, listed or unreadable ones are left alone so csc handles and
        // reports them as usual.
        private static void DropLowerDuplicates(List<string> args, string option)
        {
            var kept = new Dictionary<string, (int index, Version version)>(StringComparer.OrdinalIgnoreCase);
            var drop = new HashSet<int>();
            for (int i = 0; i < args.Count; i++)
            {
                if (!args[i].StartsWith("-" + option) && !args[i].StartsWith("/" + option))
                {
                    continue;
                }
                string path = args[i].Substring(option.Length + 1);
                if (path.IndexOfAny(new[] { '=', ',', ';' }) >= 0 || ReferenceVersion(path) is not Version version)
                {
                    continue;
                }
                string name = Path.GetFileName(path);
                if (!kept.TryGetValue(name, out var first))
                {
                    kept[name] = (i, version);
                }
                else if (version > first.version)
                {
                    drop.Add(first.index);
                    kept[name] = (i, version);
                }
                else
                {
                    drop.Add(i);
                }
            }
            for (int i = args.Count - 1; i >= 0; i--)
            {
                if (drop.Contains(i))
                {
                    args.RemoveAt(i);
                }
            }
        }

        private static Version? ReferenceVersion(string path)
        {
            try
            {
                return AssemblyName.GetAssemblyName(path).Version;
            }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or ArgumentException or BadImageFormatException)
            {
                return null;
            }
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
