"""Reads the package sources and package source mapping of a NuGet.Config."""

load(":xml.bzl", "parse_xml")

def parse_nuget_config(content):
    """Parses the parts of a NuGet.Config the nuget extension uses.

    Args:
      content: the NuGet.Config XML.

    Returns:
      A struct with `sources`, a list of (key, value) pairs in order,
      `cleared`, whether a <clear /> dropped the inherited sources, and
      `mapping`, a dict of source key to package patterns from
      <packageSourceMapping>, or None when the file has no such element.
    """
    root = parse_xml(content)
    sources = []
    cleared = False
    mapping = None
    if not root:
        return struct(sources = sources, cleared = cleared, mapping = mapping)

    sections = [root] if root.tag in ("packageSources", "packageSourceMapping") else root.children
    for section in sections:
        if section.tag == "packageSources":
            for child in section.children:
                if child.tag == "clear":
                    sources = []
                    cleared = True
                elif child.tag == "add":
                    value = child.attrs.get("value")
                    if value:
                        sources.append((child.attrs.get("key") or value, value))
        elif section.tag == "packageSourceMapping":
            if mapping == None:
                mapping = {}
            for child in section.children:
                if child.tag == "packageSource":
                    key = child.attrs.get("key")
                    if key != None:
                        patterns = mapping.setdefault(key, [])  # buildifier: disable=unused-variable
                        for pkg in child.children:
                            if pkg.tag == "package":
                                pattern = pkg.attrs.get("pattern")
                                if pattern:
                                    patterns.append(pattern)
    return struct(sources = sources, cleared = cleared, mapping = mapping)

def _score(pkg_id, pattern):
    """Returns how specifically pattern matches the lowercased pkg_id, or -1."""
    pattern = pattern.lower()
    if pattern.endswith("*"):
        prefix = pattern[:-1]
        return len(prefix) if pkg_id.startswith(prefix) else -1

    # An exact id beats every prefix.
    return 1000000 if pkg_id == pattern else -1

def check_patterns(mapping, label):
    """Fails on a pattern NuGet rejects: `*` is allowed only at the end."""
    for key, patterns in mapping.items():
        for pattern in patterns:
            if "*" in pattern[:-1]:
                fail("{}: package pattern \"{}\" of source \"{}\" has a * before its end. NuGet allows a * only as the last character.".format(label, pattern, key))

def mapped_sources(pkg_id, mapping, keys):
    """Returns the source keys that may serve pkg_id, as NuGet maps them.

    An exact id beats any prefix, the longest prefix beats shorter ones and
    `*` alone comes last. Every source whose pattern ties for the best match
    may serve the package. Ids and keys match case insensitively.

    Args:
      pkg_id: the package id.
      mapping: source key to patterns, from parse_nuget_config.
      keys: the source keys in the order they are configured. Patterns of
        other keys are ignored.

    Returns:
      The matching keys in the order of `keys`. Empty when no pattern matches.
    """
    pkg_id = pkg_id.lower()
    patterns = {}
    for key, pats in mapping.items():
        patterns.setdefault(key.lower(), []).extend(pats)
    best = -1
    scores = {}
    for key in keys:
        score = max([-1] + [_score(pkg_id, p) for p in patterns.get(key.lower(), [])])
        scores[key] = score
        if score > best:
            best = score
    if best < 0:
        return []
    return [key for key in keys if scores[key] == best]
