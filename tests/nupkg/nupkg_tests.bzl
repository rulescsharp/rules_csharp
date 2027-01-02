"""Unit tests for the NuGet package helpers."""

load("@bazel_skylib//lib:unittest.bzl", "asserts", "unittest")
load("//csharp/private:nupkg.bzl", "base64_to_hex", "build_references", "file_url", "hex_to_sri", "interceptors_namespaces", "nearest_framework", "package_framework_references", "own_analyzers_switch", "strip_signature")
load("//csharp/private:xml.bzl", "parse_xml")

# Stored zips written by Python's zipfile. UNSIGNED holds lib/a.txt and
# lib/b.txt. The signed ones add a .signature.p7s entry after or between them,
# the way NuGet signs a package.
_UNSIGNED = "\120\113\003\004\024\000\000\000\000\000\000\000\041\120\152\071\340\320\005\000\000\000\005\000\000\000\011\000\000\000\154\151\142\057\141\056\164\170\164\141\154\160\150\141\120\113\003\004\024\000\000\000\000\000\000\000\041\120\211\270\233\011\005\000\000\000\005\000\000\000\011\000\000\000\154\151\142\057\142\056\164\170\164\142\162\141\166\157\120\113\001\002\024\003\024\000\000\000\000\000\000\000\041\120\152\071\340\320\005\000\000\000\005\000\000\000\011\000\000\000\000\000\000\000\000\000\000\000\200\001\000\000\000\000\154\151\142\057\141\056\164\170\164\120\113\001\002\024\003\024\000\000\000\000\000\000\000\041\120\211\270\233\011\005\000\000\000\005\000\000\000\011\000\000\000\000\000\000\000\000\000\000\000\200\001\054\000\000\000\154\151\142\057\142\056\164\170\164\120\113\005\006\000\000\000\000\002\000\002\000\156\000\000\000\130\000\000\000\000\000"

_SIGNED_LAST = "\120\113\003\004\024\000\000\000\000\000\000\000\041\120\152\071\340\320\005\000\000\000\005\000\000\000\011\000\000\000\154\151\142\057\141\056\164\170\164\141\154\160\150\141\120\113\003\004\024\000\000\000\000\000\000\000\041\120\211\270\233\011\005\000\000\000\005\000\000\000\011\000\000\000\154\151\142\057\142\056\164\170\164\142\162\141\166\157\120\113\003\004\024\000\000\000\000\000\000\000\041\120\312\134\145\033\017\000\000\000\017\000\000\000\016\000\000\000\056\163\151\147\156\141\164\165\162\145\056\160\067\163\123\111\107\116\101\124\125\122\105\055\102\131\124\105\123\120\113\001\002\024\003\024\000\000\000\000\000\000\000\041\120\152\071\340\320\005\000\000\000\005\000\000\000\011\000\000\000\000\000\000\000\000\000\000\000\200\001\000\000\000\000\154\151\142\057\141\056\164\170\164\120\113\001\002\024\003\024\000\000\000\000\000\000\000\041\120\211\270\233\011\005\000\000\000\005\000\000\000\011\000\000\000\000\000\000\000\000\000\000\000\200\001\054\000\000\000\154\151\142\057\142\056\164\170\164\120\113\001\002\024\003\024\000\000\000\000\000\000\000\041\120\312\134\145\033\017\000\000\000\017\000\000\000\016\000\000\000\000\000\000\000\000\000\000\000\200\001\130\000\000\000\056\163\151\147\156\141\164\165\162\145\056\160\067\163\120\113\005\006\000\000\000\000\003\000\003\000\252\000\000\000\223\000\000\000\000\000"

_SIGNED_MIDDLE = "\120\113\003\004\024\000\000\000\000\000\000\000\041\120\152\071\340\320\005\000\000\000\005\000\000\000\011\000\000\000\154\151\142\057\141\056\164\170\164\141\154\160\150\141\120\113\003\004\024\000\000\000\000\000\000\000\041\120\312\134\145\033\017\000\000\000\017\000\000\000\016\000\000\000\056\163\151\147\156\141\164\165\162\145\056\160\067\163\123\111\107\116\101\124\125\122\105\055\102\131\124\105\123\120\113\003\004\024\000\000\000\000\000\000\000\041\120\211\270\233\011\005\000\000\000\005\000\000\000\011\000\000\000\154\151\142\057\142\056\164\170\164\142\162\141\166\157\120\113\001\002\024\003\024\000\000\000\000\000\000\000\041\120\152\071\340\320\005\000\000\000\005\000\000\000\011\000\000\000\000\000\000\000\000\000\000\000\200\001\000\000\000\000\154\151\142\057\141\056\164\170\164\120\113\001\002\024\003\024\000\000\000\000\000\000\000\041\120\312\134\145\033\017\000\000\000\017\000\000\000\016\000\000\000\000\000\000\000\000\000\000\000\200\001\054\000\000\000\056\163\151\147\156\141\164\165\162\145\056\160\067\163\120\113\001\002\024\003\024\000\000\000\000\000\000\000\041\120\211\270\233\011\005\000\000\000\005\000\000\000\011\000\000\000\000\000\000\000\000\000\000\000\200\001\147\000\000\000\154\151\142\057\142\056\164\170\164\120\113\005\006\000\000\000\000\003\000\003\000\252\000\000\000\223\000\000\000\000\000"

def _unsigned_unchanged_impl(ctx):
    env = unittest.begin(ctx)
    asserts.equals(env, _UNSIGNED, strip_signature(_UNSIGNED))
    return unittest.end(env)

unsigned_unchanged_test = unittest.make(_unsigned_unchanged_impl)

def _signature_last_impl(ctx):
    env = unittest.begin(ctx)
    asserts.equals(env, _UNSIGNED, strip_signature(_SIGNED_LAST))
    return unittest.end(env)

signature_last_test = unittest.make(_signature_last_impl)

def _signature_middle_impl(ctx):
    env = unittest.begin(ctx)
    asserts.equals(env, _UNSIGNED, strip_signature(_SIGNED_MIDDLE))
    return unittest.end(env)

signature_middle_test = unittest.make(_signature_middle_impl)

# An archive comment that holds the end record signature itself.
_COMMENT = "\007\000PK\005\006abc"

def _with_comment(data):
    return data[:-2] + _COMMENT

def _archive_comment_impl(ctx):
    env = unittest.begin(ctx)
    asserts.equals(env, _with_comment(_UNSIGNED), strip_signature(_with_comment(_SIGNED_LAST)))
    return unittest.end(env)

archive_comment_test = unittest.make(_archive_comment_impl)

def _base64_to_hex_impl(ctx):
    env = unittest.begin(ctx)
    asserts.equals(env, "000102ff", base64_to_hex("AAEC/w=="))
    asserts.equals(env, "fbff", base64_to_hex("+/8="))
    return unittest.end(env)

base64_to_hex_test = unittest.make(_base64_to_hex_impl)

def _hex_to_sri_impl(ctx):
    env = unittest.begin(ctx)

    # sha256 and sha512 of "abc"
    asserts.equals(env, "sha256-ungWv48Bz+pBQUDeXa4iI7ADYaOWF3qctBD/YfIAFa0=", hex_to_sri("ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"))
    asserts.equals(env, "sha512-3a81oZNherrMQXNJriBBMRLm+k6JqX6iCp7u5ktV05ohkpkqJ0/BqDa6PCOj/uu9RU1EI2Q86A4qmslPpUyknw==", hex_to_sri("DDAF35A193617ABACC417349AE20413112E6FA4E89A97EA20A9EEEE64B55D39A2192992A274FC1A836BA3C23A3FEEBBD454D4423643CE80E2A9AC94FA54CA49F"))
    asserts.equals(env, "sha256-abc=", hex_to_sri("sha256-abc="))
    return unittest.end(env)

hex_to_sri_test = unittest.make(_hex_to_sri_impl)

def _file_url_impl(ctx):
    env = unittest.begin(ctx)
    asserts.equals(env, "file:///tmp/a%20b%25/feed", file_url("/tmp/a b%/feed"))
    asserts.equals(env, "file:///C:/Users/a%20b/feed", file_url("C:\\Users\\a b\\feed"))
    return unittest.end(env)

file_url_test = unittest.make(_file_url_impl)

# Trimmed from MSTest.TestFramework 3.6.4 and MSTest.TestAdapter 3.6.4 build/net8.0.
_FRAMEWORK_TARGETS = """<Project>
  <PropertyGroup Condition=" '$(UseWinUI)' == 'true' ">
    <_TestFrameworkExtensionsRoot>$(MSBuildThisFileDirectory)../net6.0/winui/</_TestFrameworkExtensionsRoot>
  </PropertyGroup>
  <!-- <Reference Include="Commented.Out" /> -->
  <ItemGroup>
    <Reference Include="Microsoft.VisualStudio.TestPlatform.TestFramework.Extensions">
      <HintPath>$(_TestFrameworkExtensionsRoot)Microsoft.VisualStudio.TestPlatform.TestFramework.Extensions.dll</HintPath>
    </Reference>
    <Reference Include='Strong.Named, Version=1.0.0.0' />
    <Reference Include="Only.When.Set" Condition=" '$(X)' == 'true' " />
  </ItemGroup>
  <ItemGroup Condition=" '$(Y)' == 'true' ">
    <Reference Include="Conditioned.Group" />
  </ItemGroup>
  <Choose>
    <When Condition=" '$(EnableMSTestRunner)' == 'true' ">
      <ItemGroup>
        <Reference Include="Microsoft.VisualStudio.TestPlatform.MSTest.TestAdapter" />
      </ItemGroup>
    </When>
  </Choose>
  <ItemGroup>
    <Reference Include="After.Choose" />
  </ItemGroup>
</Project>
"""

def _build_references_impl(ctx):
    env = unittest.begin(ctx)
    asserts.equals(
        env,
        ["Microsoft.VisualStudio.TestPlatform.TestFramework.Extensions", "Strong.Named", "After.Choose"],
        build_references(_FRAMEWORK_TARGETS),
    )
    asserts.equals(env, [], build_references("<Project />"))
    return unittest.end(env)

build_references_test = unittest.make(_build_references_impl)

def _nearest_framework_impl(ctx):
    env = unittest.begin(ctx)

    # Microsoft.Extensions.Logging.Abstractions 10.0.0 lib/
    logging = ["net10.0", "net462", "net8.0", "net9.0", "netstandard2.0"]
    asserts.equals(env, "net8.0", nearest_framework(logging, "net8.0"))
    asserts.equals(env, "net10.0", nearest_framework(logging, "net10.0"))
    asserts.equals(env, "net10.0", nearest_framework(logging, None))

    # Microsoft.Build.Locator 1.4.1 lib/ and System.Drawing.Common 4.5.0 runtimes/unix/lib/
    asserts.equals(env, "netcoreapp2.0", nearest_framework(["net46", "netcoreapp2.0"], "net10.0"))
    asserts.equals(env, "netcoreapp2.0", nearest_framework(["netcoreapp2.0"], "net8.0"))
    asserts.equals(env, "netcoreapp1.0", nearest_framework(["netcoreapp1.0"], "net8.0"))

    # .NET beats .NET Standard whatever the versions, which beats the .NET Framework fallback.
    asserts.equals(env, "netcoreapp3.1", nearest_framework(["netstandard2.1", "netcoreapp3.1"], "net8.0"))
    asserts.equals(env, "net5.0", nearest_framework(["netstandard2.1", "net5.0"], None))
    asserts.equals(env, "netstandard1.3", nearest_framework(["net45", "netstandard1.3"], "net8.0"))
    asserts.equals(env, "net461", nearest_framework(["net45", "net461"], "net8.0"))

    # Newer and platform folders never match, unknown names only as a last resort.
    asserts.equals(env, None, nearest_framework(["net10.0"], "net8.0"))
    asserts.equals(env, "netstandard2.0", nearest_framework(["net8.0-windows7.0", "netstandard2.0"], "net8.0"))
    asserts.equals(env, None, nearest_framework(["net8.0-windows7.0"], "net8.0"))
    asserts.equals(env, "portable-net45+win8", nearest_framework(["portable-net45+win8"], "net8.0"))
    asserts.equals(env, "netstandard2.0", nearest_framework(["portable-net45+win8", "netstandard2.0"], "net8.0"))
    asserts.equals(env, "NetStandard2.0", nearest_framework(["NetStandard2.0"], "net8.0"))
    asserts.equals(env, None, nearest_framework([], "net8.0"))
    return unittest.end(env)

nearest_framework_test = unittest.make(_nearest_framework_impl)

def _parse_xml_impl(ctx):
    env = unittest.begin(ctx)
    asserts.equals(env, None, parse_xml(""))
    asserts.equals(env, None, parse_xml("<!-- only a comment -->"))

    doc = parse_xml(
        "\357\273\277" +
        """<?xml version="1.0" encoding="utf-8"?>
<!DOCTYPE root [ <!ENTITY x "a > b"> ]>
<!-- leading comment -->
<root a = "1 > 2 &amp; 3 < 4" b='x/y -> <!--c-->' c="&quot;&apos;&#65;&#x42;&#X43;&#x00E9;&amp;lt;">
  <?pi ignored ?>
  hello &amp; <![CDATA[<world> &amp;]]> &lt;end&gt;
  <child k="v" />
</root>
""",
    )
    asserts.equals(env, "root", doc.tag)
    asserts.equals(env, "1 > 2 & 3 < 4", doc.attrs["a"])
    asserts.equals(env, "x/y -> <!--c-->", doc.attrs["b"])
    asserts.equals(env, '"\'ABC' + json.decode('"\\u00e9"') + "&lt;", doc.attrs["c"])
    asserts.equals(env, "hello & <world> &amp; <end>", doc.text.strip())
    asserts.equals(env, 1, len(doc.children))
    asserts.equals(env, "child", doc.children[0].tag)
    asserts.equals(env, {"k": "v"}, doc.children[0].attrs)
    return unittest.end(env)

parse_xml_test = unittest.make(_parse_xml_impl)

def _build_references_edge_cases_impl(ctx):
    env = unittest.begin(ctx)
    xml = """<Project>
  <ItemGroup Condition="'$(N)' > '1'">
    <Reference Include="Skipped.Because.Gt.In.Condition" />
  </ItemGroup>
  <Choose>
    <Otherwise>
      <ItemGroup><Reference Include="Skipped.Otherwise" /></ItemGroup>
    </Otherwise>
  </Choose>
  <ItemGroup>
    <Reference Include = "A&amp;B.Lib, Version=1.0" />
  </ItemGroup>
</Project>"""
    asserts.equals(env, ["A&B.Lib"], build_references(xml))
    return unittest.end(env)

build_references_edge_cases_test = unittest.make(_build_references_edge_cases_impl)

def _interceptors_namespaces_impl(ctx):
    env = unittest.begin(ctx)
    xml = """<Project>
  <PropertyGroup>
    <!-- <InterceptorsNamespaces>Commented.Out</InterceptorsNamespaces> -->
    <InterceptorsNamespaces>$(InterceptorsNamespaces);My.Gen.Ns;My.Gen.Ns;@(Items);%(Meta)</InterceptorsNamespaces>
    <InterceptorsNamespaces Condition="'$(X)' > '0'">Skipped.Cond</InterceptorsNamespaces>
    <InterceptorsNamespaces><![CDATA[From.Cdata]]></InterceptorsNamespaces>
  </PropertyGroup>
  <PropertyGroup Condition="'$(OptIn)' == 'true'">
    <InterceptorsNamespaces>Skipped.Group</InterceptorsNamespaces>
  </PropertyGroup>
  <Target Name="Later">
    <PropertyGroup>
      <InterceptorsNamespaces>Skipped.Target</InterceptorsNamespaces>
    </PropertyGroup>
  </Target>
</Project>"""
    asserts.equals(env, ["My.Gen.Ns", "From.Cdata"], interceptors_namespaces(xml))
    asserts.equals(env, [], interceptors_namespaces("<Project />"))
    return unittest.end(env)

interceptors_namespaces_test = unittest.make(_interceptors_namespaces_impl)

def _own_analyzers_switch_impl(ctx):
    env = unittest.begin(ctx)
    xml = """<Project>
  <Target Name="_Remove" Condition = "'$(EnableGen)' != 'true'">
    <ItemGroup>
      <Analyzer Remove = "@(Analyzer->WithMetadataValue('NuGetPackageId', 'My.OptIn.Pkg'))" />
    </ItemGroup>
  </Target>
</Project>"""
    asserts.equals(env, "EnableGen", own_analyzers_switch(xml, "My.OptIn.Pkg"))
    asserts.equals(env, "EnableGen", own_analyzers_switch(xml, "my.optin.pkg"))
    asserts.equals(env, None, own_analyzers_switch(xml, "Other.Pkg"))

    commented = """<Project>
  <Target Name="_Remove" Condition="'$(EnableGen)' != 'true'">
    <ItemGroup>
      <!-- <Analyzer Remove="@(Analyzer->WithMetadataValue('NuGetPackageId', 'My.OptIn.Pkg'))" /> -->
    </ItemGroup>
  </Target>
</Project>"""
    asserts.equals(env, None, own_analyzers_switch(commented, "My.OptIn.Pkg"))

    conditioned_item = """<Project>
  <Target Name="_Remove" Condition="'$(EnableGen)' != 'true'">
    <ItemGroup>
      <Analyzer Condition="'$(Extra)' == '1'" Remove="@(Analyzer->WithMetadataValue('NuGetPackageId', 'My.OptIn.Pkg'))" />
    </ItemGroup>
  </Target>
</Project>"""
    asserts.equals(env, None, own_analyzers_switch(conditioned_item, "My.OptIn.Pkg"))
    return unittest.end(env)

own_analyzers_switch_test = unittest.make(_own_analyzers_switch_impl)

def _framework_nuspec(groups):
    return "<package xmlns='http://schemas.microsoft.com/packaging/2012/06/nuspec.xsd'><metadata><frameworkReferences>" + groups + "</frameworkReferences></metadata></package>"

def _package_framework_references_impl(ctx):
    env = unittest.begin(ctx)
    aspnet = ["Microsoft.AspNetCore.App"]
    web = "<frameworkReference name='Microsoft.AspNetCore.App' />"
    nuspec = _framework_nuspec(
        "<group targetFramework='.NETStandard2.0' />" +
        "<group targetFramework='.NETCoreApp3.1'>" + web + "</group>" +
        "<group targetFramework='net9.0' />" +
        "<group targetFramework='net9.0-windows7.0'><frameworkReference name='Microsoft.WindowsDesktop.App' /></group>" +
        "<group targetFramework='net11.0'><frameworkReference name='microsoft.aspnetcore.app' /></group>",
    )
    for tfm, want in {
        "net6.0": aspnet,
        "net8.0": aspnet,
        "net9.0": [],
        "net10.0": [],
        "net11.0": aspnet,
    }.items():
        asserts.equals(env, want, package_framework_references(nuspec, aspnet, tfm), tfm)
    long_name = _framework_nuspec("<group targetFramework='.NETCoreApp,Version=v8.0'>" + web + "</group>")
    asserts.equals(env, [], package_framework_references(long_name, aspnet, "net7.0"))
    asserts.equals(env, aspnet, package_framework_references(long_name, aspnet, "net8.0"))
    unsupported = _framework_nuspec("<group targetFramework='net8.0'><frameworkReference name='Microsoft.WindowsDesktop.App.WPF' /><frameworkReference name='Microsoft.NETCore.App' /></group>")
    asserts.equals(env, [], package_framework_references(unsupported, aspnet, "net8.0"))
    no_frameworks = "<package><metadata><dependencies><group targetFramework='net8.0' /></dependencies></metadata></package>"
    asserts.equals(env, [], package_framework_references(no_frameworks, aspnet, "net8.0"))
    return unittest.end(env)

package_framework_references_test = unittest.make(_package_framework_references_impl)

def nupkg_test_suite(name):
    unittest.suite(
        name,
        unsigned_unchanged_test,
        signature_last_test,
        signature_middle_test,
        archive_comment_test,
        base64_to_hex_test,
        hex_to_sri_test,
        file_url_test,
        build_references_test,
        nearest_framework_test,
        parse_xml_test,
        build_references_edge_cases_test,
        interceptors_namespaces_test,
        own_analyzers_switch_test,
        package_framework_references_test,
    )
