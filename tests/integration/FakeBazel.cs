using System;
using System.IO;
using System.Linq;
using System.Text.Json;

// Stands in for bazel in ide_project_test. It records its arguments and reports the description
// files named in FAKE_BAZEL_DESCRIPTIONS as build outputs in the build event protocol file. The
// first has only a file uri. The rest have the bytestream uri that a build uploading its events
// to a remote cache reports, so only their path prefix and name under the execution root find them.
File.WriteAllLines(Environment.GetEnvironmentVariable("FAKE_BAZEL_ARGS")!, args);
var events = args.Single(a => a.StartsWith("--build_event_json_file=", StringComparison.Ordinal)).Split('=', 2)[1];
var paths = Environment.GetEnvironmentVariable("FAKE_BAZEL_DESCRIPTIONS")!.Split(Path.PathSeparator).Select(Path.GetFullPath).ToArray();
// The last three parts of a path are its name, the one before them its path prefix, and the rest
// the execution root, as for bazel-out/k8-fastbuild/bin and tests/integration/app.csharp_ide.json.
var parts = paths[^1].Split(Path.DirectorySeparatorChar);
var execRoot = string.Join(Path.DirectorySeparatorChar, parts[..^4]);
var files = paths.Select((p, i) => i == 0
    ? (object)new { name = Path.GetFileName(p), uri = new Uri(p).AbsoluteUri }
    : new
    {
        name = string.Join('/', p.Split(Path.DirectorySeparatorChar)[^3..]),
        uri = $"bytestream://cache.example.com/blobs/{new string('0', 64)}/2",
        pathPrefix = new[] { p.Split(Path.DirectorySeparatorChar)[^4] },
    })
    .ToArray();
File.WriteAllText(events, JsonSerializer.Serialize(new { id = new { started = new { } } }) + "\n" +
    JsonSerializer.Serialize(new { id = new { workspace = new { } }, workspaceInfo = new { localExecRoot = execRoot } }) + "\n" +
    JsonSerializer.Serialize(new { id = new { namedSet = new { id = "0" } }, namedSetOfFiles = new { files } }) + "\n");
return 0;
