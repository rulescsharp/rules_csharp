"""Reads the package sources and package source mapping of a NuGet.Config."""

def _extract_attr(tag_str, attr_name):
    for quote in ['"', "'"]:
        key = " " + attr_name + "=" + quote
        pos = (" " + tag_str.replace("\n", " ").replace("\r", " ").replace("\t", " ")).find(key)
        if pos != -1:
            start = pos + len(key) - 1
            end = tag_str.find(quote, start)
            if end != -1:
                return tag_str[start:end]
    return None

def _extract_block(content, start_tag, end_tag):
    start = content.find(start_tag)
    if start == -1:
        return None
    start += len(start_tag)
    end = content.find(end_tag, start)
    if end == -1:
        return None
    return content[start:end]

def _strip_comments(content):
    parts = content.split("<!--")
    return parts[0] + "".join([p[p.find("-->") + 3:] if "-->" in p else "" for p in parts[1:]])

def _tags(block):
    """Yields (name, closing, tag text) for each tag in block.

    Goes by tags, not lines, since a tag can share a line or span several.
    """
    tags = []
    for tag in block.split("<")[1:]:
        tag = tag.split(">")[0]
        closing = tag.startswith("/")
        name = tag.replace("/", " ").replace("\n", " ").replace("\r", " ").replace("\t", " ").strip().split(" ")[0]
        tags.append((name, closing, tag))
    return tags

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
    content = _strip_comments(content)
    sources = []
    cleared = False
    for name, closing, tag in _tags(_extract_block(content, "<packageSources>", "</packageSources>") or ""):
        if closing:
            continue
        if name == "clear":
            sources = []
            cleared = True
        elif name == "add":
            value = _extract_attr(tag, "value")
            if value:
                sources.append((_extract_attr(tag, "key") or value, value))

    mapping = None
    block = _extract_block(content, "<packageSourceMapping>", "</packageSourceMapping>")
    if block != None:
        mapping = {}
        key = None
        for name, closing, tag in _tags(block):
            if name == "packageSource":
                key = None if closing else _extract_attr(tag, "key")
                if key != None:
                    mapping.setdefault(key, [])
            elif name == "package" and not closing and key != None:
                pattern = _extract_attr(tag, "pattern")
                if pattern:
                    mapping[key].append(pattern)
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
