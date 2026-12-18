"""Pure-Starlark single-pass XML parser for NuGet.Config and MSBuild files."""

_WS = " \t\r\n"
_BOM = json.decode('"\\ufeff"')
_HEX = "0123456789abcdef"
_HEX_DIGITS = "0123456789abcdefABCDEF"

_ASCII = (
    "\000\001\002\003\004\005\006\007\010\011\012\013\014\015\016\017" +
    "\020\021\022\023\024\025\026\027\030\031\032\033\034\035\036\037" +
    "\040\041\042\043\044\045\046\047\050\051\052\053\054\055\056\057" +
    "\060\061\062\063\064\065\066\067\070\071\072\073\074\075\076\077" +
    "\100\101\102\103\104\105\106\107\110\111\112\113\114\115\116\117" +
    "\120\121\122\123\124\125\126\127\130\131\132\133\134\135\136\137" +
    "\140\141\142\143\144\145\146\147\150\151\152\153\154\155\156\157" +
    "\160\161\162\163\164\165\166\167\170\171\172\173\174\175\176\177"
)

_ENTITIES = {
    "amp": "&",
    "lt": "<",
    "gt": ">",
    "quot": '"',
    "apos": "'",
}

def _hex4(n):
    return _HEX[(n >> 12) & 0xf] + _HEX[(n >> 8) & 0xf] + _HEX[(n >> 4) & 0xf] + _HEX[n & 0xf]

def _decode_entity(ref):
    if ref in _ENTITIES:
        return _ENTITIES[ref]
    if not ref.startswith("#"):
        return None
    body = ref[1:]
    if body.startswith("x") or body.startswith("X"):
        digits = body[1:]
        if not digits or not all([c in _HEX_DIGITS for c in digits.elems()]):
            return None
        code = int(digits, 16)
    else:
        if not body or not body.isdigit():
            return None
        code = int(body, 10)
    if code <= 0 or code > 0x10FFFF or (0xD800 <= code and code <= 0xDFFF):
        return None
    if code < 128:
        return _ASCII[code]
    if code <= 0xFFFF:
        return json.decode('"\\u' + _hex4(code) + '"')
    rem = code - 0x10000
    hi = 0xD800 + (rem >> 10)
    lo = 0xDC00 + (rem & 0x3FF)
    return json.decode('"\\u' + _hex4(hi) + "\\u" + _hex4(lo) + '"')

def _unescape(text):
    if "&" not in text:
        return text
    out = []
    pos = 0
    n = len(text)
    for _ in range(n + 1):
        amp = text.find("&", pos)
        if amp < 0:
            out.append(text[pos:])
            break
        if amp > pos:
            out.append(text[pos:amp])
        semi = text.find(";", amp + 1)
        if semi < 0:
            out.append(text[amp:])
            break
        replacement = _decode_entity(text[amp + 1:semi])
        if replacement != None:
            out.append(replacement)
            pos = semi + 1
        else:
            out.append("&")
            pos = amp + 1
    return "".join(out)

def _skip_ws(text, i, n):
    for _ in range(n - i):
        if text[i] not in _WS:
            return i
        i += 1
    return n

def _skip_decl(text, pos, n):
    i = pos + 2
    quote = ""
    depth = 0
    for _ in range(n - i):
        c = text[i]
        i += 1
        if quote:
            if c == quote:
                quote = ""
        elif c == '"' or c == "'":
            quote = c
        elif c == "[":
            depth += 1
        elif c == "]" and depth > 0:
            depth -= 1
        elif c == ">" and depth == 0:
            return i
    return n

def _parse_tag(text, pos, n):
    i = pos + 1
    name_start = i
    for _ in range(n - i):
        c = text[i]
        if c in _WS or c == "/" or c == ">":
            break
        i += 1
    tag_name = text[name_start:i]
    if not tag_name:
        return (pos + 1, None, {}, False)

    attrs = {}
    self_closing = False
    for _ in range(n - i + 1):
        i = _skip_ws(text, i, n)
        if i >= n:
            break
        c = text[i]
        if c == ">":
            i += 1
            break
        if c == "/":
            if i + 1 < n and text[i + 1] == ">":
                self_closing = True
                i += 2
                break
            i += 1
            continue

        attr_start = i
        for _ in range(n - i):
            ch = text[i]
            if ch in _WS or ch == "=" or ch == "/" or ch == ">":
                break
            i += 1
        attr_name = text[attr_start:i]
        if not attr_name:
            i += 1
            continue

        i = _skip_ws(text, i, n)
        if i < n and text[i] == "=":
            i = _skip_ws(text, i + 1, n)
            if i < n and (text[i] == '"' or text[i] == "'"):
                q = text[i]
                val_start = i + 1
                val_end = text.find(q, val_start)
                if val_end < 0:
                    attrs[attr_name] = _unescape(text[val_start:])
                    i = n
                else:
                    attrs[attr_name] = _unescape(text[val_start:val_end])
                    i = val_end + 1
            else:
                val_start = i
                for _ in range(n - i):
                    ch = text[i]
                    if ch in _WS or ch == "/" or ch == ">":
                        break
                    i += 1
                attrs[attr_name] = _unescape(text[val_start:i])
        else:
            attrs[attr_name] = ""
    return (i, tag_name, attrs, self_closing)

def _close_node(stack):
    node = stack.pop()
    stack[-1]["children"].append(struct(
        tag = node["tag"],
        attrs = node["attrs"],
        text = "".join(node["text"]),
        children = node["children"],
    ))

def parse_xml(text):
    """Parses an XML document into a tree of element structs.

    Each element is `struct(tag = ..., attrs = ..., text = ..., children = ...)`.
    Returns the root element, or None when the document has no elements.
    """
    if text.startswith(_BOM):
        text = text[1:]
    elif text.startswith("\357\273\277"):
        text = text[3:]

    n = len(text)
    pos = 0
    stack = [{"tag": "", "attrs": {}, "text": [], "children": []}]

    for _ in range(n + 1):
        if pos >= n:
            break
        if text[pos] != "<":
            lt = text.find("<", pos)
            if lt < 0:
                chunk = text[pos:]
                pos = n
            else:
                chunk = text[pos:lt]
                pos = lt
            if len(stack) > 1:
                stack[-1]["text"].append(_unescape(chunk))
            continue

        if text.startswith("<!--", pos):
            end = text.find("-->", pos + 4)
            pos = n if end < 0 else end + 3
        elif text.startswith("<![CDATA[", pos):
            end = text.find("]]>", pos + 9)
            if end < 0:
                chunk = text[pos + 9:]
                pos = n
            else:
                chunk = text[pos + 9:end]
                pos = end + 3
            if len(stack) > 1:
                stack[-1]["text"].append(chunk)
        elif text.startswith("<?", pos):
            end = text.find("?>", pos + 2)
            pos = n if end < 0 else end + 2
        elif text.startswith("<!", pos):
            pos = _skip_decl(text, pos, n)
        elif text.startswith("</", pos):
            gt = text.find(">", pos + 2)
            if gt < 0:
                pos = n
                break
            close_tag = text[pos + 2:gt].strip()
            pos = gt + 1
            match = -1
            for idx in range(len(stack) - 1, 0, -1):
                if stack[idx]["tag"] == close_tag:
                    match = idx
                    break
            if match > 0:
                for _ in range(len(stack) - match):
                    _close_node(stack)
        else:
            pos, tag_name, attrs, self_closing = _parse_tag(text, pos, n)
            if tag_name == None:
                if len(stack) > 1:
                    stack[-1]["text"].append("<")
            elif self_closing:
                stack[-1]["children"].append(struct(
                    tag = tag_name,
                    attrs = attrs,
                    text = "",
                    children = [],
                ))
            else:
                stack.append({
                    "tag": tag_name,
                    "attrs": attrs,
                    "text": [],
                    "children": [],
                })

    for _ in range(len(stack) - 1):
        _close_node(stack)

    roots = stack[0]["children"]
    return roots[0] if roots else None
