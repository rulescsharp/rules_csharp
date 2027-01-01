using System;
using System.Diagnostics;
using System.IO;
using RulesCsharp.Tests;

var sync = Runfiles.Find("//csharp:sync", key => key.EndsWith("csharp/sync" + (OperatingSystem.IsWindows() ? ".exe" : ""), StringComparison.Ordinal));
Console.WriteLine($"Using sync tool: {sync}");

void Expect(bool condition, string failure)
{
    if (!condition)
    {
        throw new Exception("FAILED: " + failure);
    }
}

bool FileHas(string path, string text) => File.ReadAllText(path).Contains(text, StringComparison.Ordinal);

// Runs sync's dotnet against a private home. NuGet on Windows finds its user and machine-wide config folders
// through APPDATA and ProgramFiles, which a Bazel test doesn't inherit, so point those at the home too.
void IsolateDotnet(ProcessStartInfo psi, string home)
{
    psi.Environment.Remove("DOTNET_ROOT");
    psi.Environment["DOTNET_MULTILEVEL_LOOKUP"] = "0";
    psi.Environment["DOTNET_NOLOGO"] = "1";
    psi.Environment["DOTNET_CLI_TELEMETRY_OPTOUT"] = "1";
    psi.Environment["DOTNET_SKIP_FIRST_TIME_EXPERIENCE"] = "1";
    psi.Environment["DOTNET_CLI_HOME"] = home;
    psi.Environment["NUGET_PACKAGES"] = Path.Combine(home, "packages");
    psi.Environment["HOME"] = home;
    psi.Environment["USERPROFILE"] = home;
    psi.Environment["APPDATA"] = home;
    psi.Environment["LOCALAPPDATA"] = home;
    psi.Environment["ProgramFiles"] = home;
    psi.Environment["ProgramFiles(x86)"] = home;
}

// --bootstrap-lock restores a real lock file and writes the props for a project below the workspace root. The
// workspace sits under directories named bin and bazel-x, which only paths inside the workspace may skip.
var bootRoot = Path.Combine(Environment.GetEnvironmentVariable("TEST_TMPDIR") ?? Path.GetTempPath(), "bin", "bazel-x", "bootstrap_ws");
var feed = Path.Combine(bootRoot, "feed");
Directory.CreateDirectory(feed);
using (var nupkg = System.IO.Compression.ZipFile.Open(Path.Combine(feed, "local.pkg.1.0.0.nupkg"), System.IO.Compression.ZipArchiveMode.Create))
using (var nuspec = new StreamWriter(nupkg.CreateEntry("Local.Pkg.nuspec").Open()))
{
    nuspec.Write("""
        <?xml version="1.0" encoding="utf-8"?>
        <package xmlns="http://schemas.microsoft.com/packaging/2013/05/nuspec.xsd">
          <metadata>
            <id>Local.Pkg</id>
            <version>1.0.0</version>
            <authors>test</authors>
            <description>test</description>
          </metadata>
        </package>
        """);
}
File.WriteAllText(Path.Combine(bootRoot, "NuGet.Config"), $"<configuration>\n  <packageSources>\n    <clear />\n    <add key=\"local\" value=\"{feed}\" />\n  </packageSources>\n</configuration>\n");
// The package comes from Directory.Build.props with warnings as errors, as in many repos, so restoring the
// scratch project must not add it twice (NU1504).
File.WriteAllText(Path.Combine(bootRoot, "Directory.Build.props"), """
    <Project>
      <PropertyGroup>
        <TreatWarningsAsErrors>true</TreatWarningsAsErrors>
      </PropertyGroup>
      <ItemGroup>
        <PackageReference Include="Local.Pkg" Version="1.0.0" />
      </ItemGroup>
    </Project>
    """);
// sync restores with the newest SDK this repo registers, which brings its own targeting packs, so the project
// targets that SDK's framework and the local feed needs only Local.Pkg.
var app = Path.Combine(bootRoot, "src", "App");
Directory.CreateDirectory(app);
File.WriteAllText(Path.Combine(app, "App.csproj"), """
    <Project Sdk="Microsoft.NET.Sdk">
      <PropertyGroup>
        <TargetFramework>net11.0</TargetFramework>
      </PropertyGroup>
    </Project>
    """);
var bootHome = Path.Combine(bootRoot, "home");
var bootPsi = new ProcessStartInfo(sync) { UseShellExecute = false, RedirectStandardError = true };
bootPsi.ArgumentList.Add("--workspace=" + bootRoot);
bootPsi.ArgumentList.Add("--bootstrap-lock");
IsolateDotnet(bootPsi, bootHome);
using (var p = Process.Start(bootPsi)!)
{
    string error = p.StandardError.ReadToEnd();
    p.WaitForExit();
    Console.Error.Write(error);
    // Hosted runners also have dotnet on PATH, which sync must not fall back to.
    Expect(!error.Contains("No toolchain SDK in sync's runfiles", StringComparison.Ordinal), "sync restored with dotnet from PATH, not the toolchain's SDK.");
    Expect(p.ExitCode == 0, "sync --bootstrap-lock of a PackageReference project exited nonzero.");
}
var bootLock = Path.Combine(bootRoot, "packages.lock.json");
Expect(File.Exists(bootLock), "--bootstrap-lock wrote no packages.lock.json.");
Console.WriteLine(File.ReadAllText(bootLock));
Expect(FileHas(bootLock, "\"Local.Pkg\""), "Local.Pkg missing from the bootstrapped packages.lock.json.");
Expect(!FileHas(bootLock, "\"contentHash\": \"\""), "--bootstrap-lock wrote an empty contentHash instead of restoring.");
var bootProps = Path.Combine(bootRoot, "Directory.Packages.props");
Expect(FileHas(bootProps, "<PackageVersion Include=\"Local.Pkg\" Version=\"1.0.0\""), "Local.Pkg missing from the bootstrapped Directory.Packages.props.");
Expect(!Directory.Exists(Path.Combine(bootRoot, ".bootstrap-lock")), "--bootstrap-lock left its scratch project behind.");
Console.WriteLine("--bootstrap-lock restored a lock file with content hashes.");

// Under central package management a project's VersionOverride wins over the central version, so the lock holds it.
var cpmRoot = Path.Combine(Environment.GetEnvironmentVariable("TEST_TMPDIR") ?? Path.GetTempPath(), "cpm_ws");
var cpmFeed = Path.Combine(cpmRoot, "feed");
Directory.CreateDirectory(cpmFeed);
foreach (var version in new[] { "1.0.0", "2.0.0" })
{
    using var nupkg = System.IO.Compression.ZipFile.Open(Path.Combine(cpmFeed, $"local.pkg.{version}.nupkg"), System.IO.Compression.ZipArchiveMode.Create);
    using var nuspec = new StreamWriter(nupkg.CreateEntry("Local.Pkg.nuspec").Open());
    nuspec.Write($"<package><metadata><id>Local.Pkg</id><version>{version}</version><authors>test</authors><description>test</description></metadata></package>");
}
File.WriteAllText(Path.Combine(cpmRoot, "NuGet.Config"), $"<configuration>\n  <packageSources>\n    <clear />\n    <add key=\"local\" value=\"{cpmFeed}\" />\n  </packageSources>\n</configuration>\n");
File.WriteAllText(Path.Combine(cpmRoot, "Directory.Packages.props"), """
    <Project>
      <PropertyGroup>
        <ManagePackageVersionsCentrally>true</ManagePackageVersionsCentrally>
      </PropertyGroup>
      <ItemGroup>
        <PackageVersion Include="Local.Pkg" Version="1.0.0" />
      </ItemGroup>
    </Project>
    """);
File.WriteAllText(Path.Combine(cpmRoot, "App.csproj"), """
    <Project Sdk="Microsoft.NET.Sdk">
      <PropertyGroup>
        <TargetFramework>net11.0</TargetFramework>
      </PropertyGroup>
      <ItemGroup>
        <PackageReference Include="Local.Pkg" VersionOverride="2.0.0" />
      </ItemGroup>
    </Project>
    """);
var cpmPsi = new ProcessStartInfo(sync) { UseShellExecute = false };
cpmPsi.ArgumentList.Add("--workspace=" + cpmRoot);
cpmPsi.ArgumentList.Add("--bootstrap-lock");
IsolateDotnet(cpmPsi, Path.Combine(cpmRoot, "home"));
using (var p = Process.Start(cpmPsi)!)
{
    p.WaitForExit();
    Expect(p.ExitCode == 0, "sync --bootstrap-lock of a VersionOverride project exited nonzero.");
}
var cpmLock = File.ReadAllText(Path.Combine(cpmRoot, "packages.lock.json"));
Expect(cpmLock.Contains("\"resolved\": \"2.0.0\"", StringComparison.Ordinal), "--bootstrap-lock locked the central version instead of VersionOverride:\n" + cpmLock);

// A multi-targeted project's outer build drops ItemGroups conditioned on TargetFramework, so the lock
// needs the packages its inner builds reference.
var tfmRoot = Path.Combine(Environment.GetEnvironmentVariable("TEST_TMPDIR") ?? Path.GetTempPath(), "tfm_ws");
Directory.CreateDirectory(tfmRoot);
File.Copy(Path.Combine(cpmRoot, "NuGet.Config"), Path.Combine(tfmRoot, "NuGet.Config"));
File.WriteAllText(Path.Combine(tfmRoot, "App.csproj"), """
    <Project Sdk="Microsoft.NET.Sdk">
      <PropertyGroup>
        <TargetFrameworks>net11.0</TargetFrameworks>
      </PropertyGroup>
      <ItemGroup Condition="'$(TargetFramework)' == 'net11.0'">
        <PackageReference Include="Local.Pkg" Version="2.0.0" />
      </ItemGroup>
    </Project>
    """);
var tfmPsi = new ProcessStartInfo(sync) { UseShellExecute = false };
tfmPsi.ArgumentList.Add("--workspace=" + tfmRoot);
tfmPsi.ArgumentList.Add("--bootstrap-lock");
IsolateDotnet(tfmPsi, Path.Combine(tfmRoot, "home"));
using (var p = Process.Start(tfmPsi)!)
{
    p.WaitForExit();
    Expect(p.ExitCode == 0, "sync --bootstrap-lock of a multi-targeted project exited nonzero.");
}
var tfmLock = Path.Combine(tfmRoot, "packages.lock.json");
Expect(File.Exists(tfmLock) && FileHas(tfmLock, "\"Local.Pkg\""), "--bootstrap-lock dropped a package conditioned on TargetFramework.");

// NuGet ids are case-insensitive. BUILD files use the casing restore recorded in the lock file,
// both when sync creates the lock and when it reuses one.
var caseRoot = Path.Combine(Environment.GetEnvironmentVariable("TEST_TMPDIR") ?? Path.GetTempPath(), "package_case_ws");
var caseFeed = Path.Combine(caseRoot, "feed");
Directory.CreateDirectory(caseFeed);
using (var nupkg = System.IO.Compression.ZipFile.Open(Path.Combine(caseFeed, "acme.api.1.0.0.nupkg"), System.IO.Compression.ZipArchiveMode.Create))
using (var nuspec = new StreamWriter(nupkg.CreateEntry("Acme.Api.nuspec").Open()))
{
    nuspec.Write("<package><metadata><id>Acme.Api</id><version>1.0.0</version><authors>test</authors><description>test</description></metadata></package>");
}
File.WriteAllText(Path.Combine(caseRoot, "NuGet.Config"), $"<configuration><packageSources><clear /><add key=\"local\" value=\"{caseFeed}\" /></packageSources></configuration>");
foreach (var (dir, id) in new[] { ("Fresh", "AcMe.API"), ("Existing", "acme.API") })
{
    string projectDir = Path.Combine(caseRoot, dir);
    Directory.CreateDirectory(projectDir);
    File.WriteAllText(Path.Combine(projectDir, dir + ".csproj"), $"<Project Sdk=\"Microsoft.NET.Sdk\"><PropertyGroup><TargetFramework>net11.0</TargetFramework></PropertyGroup><ItemGroup><PackageReference Include=\"{id}\" Version=\"1.0.0\" /></ItemGroup></Project>");
    var psi = new ProcessStartInfo(sync) { UseShellExecute = false };
    psi.ArgumentList.Add($"--workspace={caseRoot}");
    psi.ArgumentList.Add("--from-csproj");
    IsolateDotnet(psi, Path.Combine(caseRoot, ".home"));
    using (var p = Process.Start(psi)!)
    {
        p.WaitForExit();
        Expect(p.ExitCode == 0, $"sync --from-csproj with PackageReference {id} exited nonzero.");
    }
    string build = File.ReadAllText(Path.Combine(projectDir, "BUILD.bazel"));
    Expect(build.Contains("\"@nuget//:Acme.Api\"", StringComparison.Ordinal), $"PackageReference {id} did not become @nuget//:Acme.Api, the id in packages.lock.json:\n" + build);
}
Console.WriteLine("--from-csproj matched NuGet package ids without regard to case.");

// The combined restore puts every package under every framework. A net11.0 package must not fail because
// another project targets net8.0, but the same package referenced by the net8.0 project itself still fails.
var compatRoot = Path.Combine(Environment.GetEnvironmentVariable("TEST_TMPDIR") ?? Path.GetTempPath(), "compat_ws");
var compatFeed = Path.Combine(compatRoot, "feed");
Directory.CreateDirectory(compatFeed);
using (var nupkg = System.IO.Compression.ZipFile.Open(Path.Combine(compatFeed, "new.pkg.1.0.0.nupkg"), System.IO.Compression.ZipArchiveMode.Create))
{
    using (var nuspec = new StreamWriter(nupkg.CreateEntry("New.Pkg.nuspec").Open()))
        nuspec.Write("<package><metadata><id>New.Pkg</id><version>1.0.0</version><authors>test</authors><description>test</description><dependencies><group targetFramework='net11.0' /></dependencies></metadata></package>");
    using (var lib = new StreamWriter(nupkg.CreateEntry("lib/net11.0/New.Pkg.dll").Open()))
        lib.Write("placeholder");
}
// The newest SDK downloads targeting packs to restore older frameworks. Empty packages stand in for them.
// Bazel 7 also exposes external files under _main/external. Use the top-level SDK repository.
var bundled = Runfiles.Find("Microsoft.NETCoreSdk.BundledVersions.props", key => !key.StartsWith("_main/", StringComparison.Ordinal) && key.EndsWith("/Microsoft.NETCoreSdk.BundledVersions.props", StringComparison.Ordinal));
var frameworkRefs = System.Xml.Linq.XDocument.Load(bundled).Descendants("KnownFrameworkReference").Where(e => (string?)e.Attribute("TargetFramework") is "net8.0" or "net11.0").ToList();
// Windows also downloads Microsoft.WindowsDesktop.App.Ref for other frameworks.
foreach (var pack in frameworkRefs.DistinctBy(e => ((string?)e.Attribute("TargetingPackName"), (string?)e.Attribute("TargetingPackVersion"))))
{
    string id = (string)pack.Attribute("TargetingPackName")!;
    string packVersion = (string)pack.Attribute("TargetingPackVersion")!;
    using var nupkg = System.IO.Compression.ZipFile.Open(Path.Combine(compatFeed, id.ToLowerInvariant() + "." + packVersion + ".nupkg"), System.IO.Compression.ZipArchiveMode.Create);
    using var nuspec = new StreamWriter(nupkg.CreateEntry(id + ".nuspec").Open());
    nuspec.Write("<package><metadata><id>" + id + "</id><version>" + packVersion + "</version><authors>test</authors><description>test</description></metadata></package>");
}
File.Copy(Path.Combine(cpmFeed, "local.pkg.1.0.0.nupkg"), Path.Combine(compatFeed, "local.pkg.1.0.0.nupkg"));
File.WriteAllText(Path.Combine(compatRoot, "NuGet.Config"), $"<configuration><packageSources><clear /><add key='local' value='{compatFeed}' /></packageSources></configuration>");
foreach (var (dir, framework, id) in new[] { ("Old", "net8.0", "Local.Pkg"), ("New", "net11.0", "New.Pkg") })
{
    Directory.CreateDirectory(Path.Combine(compatRoot, dir));
    File.WriteAllText(Path.Combine(compatRoot, dir, dir + ".csproj"), $"<Project Sdk='Microsoft.NET.Sdk'><PropertyGroup><TargetFramework>{framework}</TargetFramework></PropertyGroup><ItemGroup><PackageReference Include='{id}' Version='1.0.0' /></ItemGroup></Project>");
}
int CompatRestore()
{
    var psi = new ProcessStartInfo(sync) { UseShellExecute = false, RedirectStandardOutput = true };
    psi.ArgumentList.Add($"--workspace={compatRoot}");
    // Exercise the targeting packs that restore downloads on Windows, also when the test runs on Linux or macOS.
    psi.Environment["EnableWindowsTargeting"] = "true";
    psi.ArgumentList.Add("--bootstrap-lock");
    IsolateDotnet(psi, Path.Combine(compatRoot, ".home"));
    using var p = Process.Start(psi)!;
    string output = p.StandardOutput.ReadToEnd();
    p.WaitForExit();
    Console.Write(output);
    return p.ExitCode;
}
Expect(CompatRestore() == 0, "--bootstrap-lock failed on a package that is incompatible only with another project's target framework.");
var compatLock = Path.Combine(compatRoot, "packages.lock.json");
using (var doc = System.Text.Json.JsonDocument.Parse(File.ReadAllText(compatLock)))
{
    var deps = doc.RootElement.GetProperty("dependencies");
    Expect(deps.GetProperty("net11.0").TryGetProperty("New.Pkg", out _) && deps.GetProperty("net8.0").TryGetProperty("Local.Pkg", out _), "--bootstrap-lock dropped a package.");
    Expect(!deps.GetProperty("net8.0").TryGetProperty("New.Pkg", out _), "--bootstrap-lock locked New.Pkg for net8.0, which doesn't use it.");
}
File.Delete(compatLock);
File.Delete(Path.Combine(compatRoot, "Directory.Packages.props"));
File.WriteAllText(Path.Combine(compatRoot, "Old", "Old.csproj"), "<Project Sdk='Microsoft.NET.Sdk'><PropertyGroup><TargetFramework>net8.0</TargetFramework></PropertyGroup><ItemGroup><PackageReference Include='New.Pkg' Version='1.0.0' /></ItemGroup></Project>");
Expect(CompatRestore() != 0 && !File.Exists(compatLock), "--bootstrap-lock hid a package that is incompatible with its own project's target framework.");
Console.WriteLine("--bootstrap-lock restored packages only for the frameworks that use them after a compatibility error.");

return 0;
