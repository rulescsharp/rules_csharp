"""Unit tests for the NuGet.Config parsing and package source mapping of the nuget extension."""

load("@bazel_skylib//lib:unittest.bzl", "asserts", "unittest")
load("//csharp/private:nuget_config.bzl", "mapped_sources", "parse_nuget_config")

_CONFIG = """<?xml version="1.0" encoding="utf-8"?>
<configuration>
  <packageSources>
    <!-- <add key="old" value="https://old.example/v3/index.json" /> -->
    <clear />
    <add key="nuget.org" value="https://api.nuget.org/v3/index.json" protocolVersion="3" />
    <add value='https://contoso.example/v3/index.json'
         key='contoso' />
  </packageSources>
  <packageSourceMapping>
    <packageSource key="nuget.org">
      <package pattern="*" />
    </packageSource>
    <packageSource key="contoso">
      <package pattern="Contoso.*" />
      <package pattern="NuGet.Common" />
    </packageSource>
  </packageSourceMapping>
</configuration>
"""

def _parses_sources_and_mapping_impl(ctx):
    env = unittest.begin(ctx)
    parsed = parse_nuget_config(_CONFIG)
    asserts.equals(env, [
        ("nuget.org", "https://api.nuget.org/v3/index.json"),
        ("contoso", "https://contoso.example/v3/index.json"),
    ], parsed.sources)
    asserts.true(env, parsed.cleared)
    asserts.equals(env, {"nuget.org": ["*"], "contoso": ["Contoso.*", "NuGet.Common"]}, parsed.mapping)
    return unittest.end(env)

parses_sources_and_mapping_test = unittest.make(_parses_sources_and_mapping_impl)

def _no_mapping_is_none_impl(ctx):
    env = unittest.begin(ctx)
    parsed = parse_nuget_config("""<configuration><packageSources>
<add key="a" value="https://a.example/v3/index.json" /></packageSources>
<!-- <packageSourceMapping></packageSourceMapping> --></configuration>""")
    asserts.equals(env, [("a", "https://a.example/v3/index.json")], parsed.sources)
    asserts.false(env, parsed.cleared)
    asserts.equals(env, None, parsed.mapping)
    asserts.equals(env, {}, parse_nuget_config("<configuration><packageSourceMapping></packageSourceMapping></configuration>").mapping)
    return unittest.end(env)

no_mapping_is_none_test = unittest.make(_no_mapping_is_none_impl)

def _most_specific_pattern_wins_impl(ctx):
    env = unittest.begin(ctx)
    mapping = {
        "all": ["*"],
        "contoso": ["Contoso.*"],
        "core": ["Contoso.Core.*"],
        "exact": ["Contoso.Core.Utils"],
    }
    keys = ["all", "contoso", "core", "exact"]
    asserts.equals(env, ["exact"], mapped_sources("Contoso.Core.Utils", mapping, keys))
    asserts.equals(env, ["core"], mapped_sources("Contoso.Core.Utils.Extra", mapping, keys))
    asserts.equals(env, ["contoso"], mapped_sources("Contoso.Web", mapping, keys))
    asserts.equals(env, ["all"], mapped_sources("Newtonsoft.Json", mapping, keys))
    return unittest.end(env)

most_specific_pattern_wins_test = unittest.make(_most_specific_pattern_wins_impl)

def _ties_keep_every_source_impl(ctx):
    env = unittest.begin(ctx)
    mapping = {"a": ["Contoso.*", "Shared"], "b": ["Shared", "contoso.*"], "c": ["*"]}
    asserts.equals(env, ["a", "b"], mapped_sources("Contoso.Lib", mapping, ["a", "b", "c"]))
    asserts.equals(env, ["b", "a"], mapped_sources("Shared", mapping, ["b", "a", "c"]))
    return unittest.end(env)

ties_keep_every_source_test = unittest.make(_ties_keep_every_source_impl)

def _ids_and_keys_ignore_case_impl(ctx):
    env = unittest.begin(ctx)
    mapping = {"Contoso": ["CONTOSO.*", "nuget.common"]}
    asserts.equals(env, ["contoso"], mapped_sources("contoso.lib", mapping, ["contoso"]))
    asserts.equals(env, ["contoso"], mapped_sources("NuGet.Common", mapping, ["contoso"]))
    return unittest.end(env)

ids_and_keys_ignore_case_test = unittest.make(_ids_and_keys_ignore_case_impl)

def _no_match_is_empty_impl(ctx):
    env = unittest.begin(ctx)
    mapping = {"a": ["Contoso.*", "NuGet.Common"], "gone": ["*"]}
    asserts.equals(env, [], mapped_sources("Newtonsoft.Json", mapping, ["a"]))

    # An exact pattern is not a prefix.
    asserts.equals(env, [], mapped_sources("NuGet.Common.Extra", mapping, ["a"]))

    # A prefix pattern keeps its dot.
    asserts.equals(env, [], mapped_sources("Contoso", mapping, ["a"]))
    return unittest.end(env)

no_match_is_empty_test = unittest.make(_no_match_is_empty_impl)

def _xml_edge_cases_impl(ctx):
    env = unittest.begin(ctx)
    parsed = parse_nuget_config(
        json.decode('"\\ufeff"') +
        """<?xml version="1.0" encoding="utf-8"?>
<!DOCTYPE configuration>
<configuration>
  <packageSources xmlns="urn:example" extra="a > b">
    <!-- comment before add -->
    <add key = "a&amp;b" value = "https://feed.example/v3/index.json?x=1&amp;y=2" />
    <add key="comment-like" value="https://feed.example/<!--not-a-comment-->" />
  </packageSources>
  <packageSourceMapping />
</configuration>
""",
    )
    asserts.equals(env, [
        ("a&b", "https://feed.example/v3/index.json?x=1&y=2"),
        ("comment-like", "https://feed.example/<!--not-a-comment-->"),
    ], parsed.sources)
    asserts.false(env, parsed.cleared)
    asserts.equals(env, {}, parsed.mapping)
    return unittest.end(env)

xml_edge_cases_test = unittest.make(_xml_edge_cases_impl)

def nuget_config_test_suite(name):
    unittest.suite(
        name,
        parses_sources_and_mapping_test,
        no_mapping_is_none_test,
        most_specific_pattern_wins_test,
        ties_keep_every_source_test,
        ids_and_keys_ignore_case_test,
        no_match_is_empty_test,
        xml_edge_cases_test,
    )
