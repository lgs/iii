# Copyright Motia LLC and/or licensed to Motia LLC under one or more
# contributor license agreements. Licensed under the Apache License 2.0.
# See LICENSE file for details.
"""Filter path parsing (`\.`, `\\`, roots, canonical indices) and resolution."""

from std.collections import List, Optional
from iii.internal.json import JsonValue
from .value import FILTER_MAX_PATH_SEGMENTS


struct FilterSegment(Copyable, Movable):
    var key: String
    var index: Int  # canonical decimal array index >= 0, or -1

    def __init__(out self, key: String, index: Int):
        self.key = key
        self.index = index


struct FilterPath(Copyable, Movable):
    var raw: String
    var root: String
    var is_at: Bool
    var segments: List[FilterSegment]

    def __init__(
        out self,
        raw: String,
        root: String,
        is_at: Bool,
        var segments: List[FilterSegment],
    ):
        self.raw = raw
        self.root = root
        self.is_at = is_at
        self.segments = segments^

    def index_key(self) -> String:
        var out = self.root
        for i in range(len(self.segments)):
            var k = self.segments[i].key
            out += "/" + String(k.byte_length()) + ":" + k
        return out


def _is_valid_doc_root(root: String) -> Bool:
    return (
        root == "input"
        or root == "output"
        or root == "error"
        or root == "caller"
        or root == "metadata"
    )


def _canonical_index(s: String) -> Int:
    var b = s.as_bytes()
    if len(b) == 0:
        return -1
    if b[0] == UInt8(ord("0")) and len(b) > 1:
        return -1
    var n: Int = 0
    for i in range(len(b)):
        var c = b[i]
        if c < UInt8(ord("0")) or c > UInt8(ord("9")):
            return -1
        # Guard against signed 64-bit overflow
        var d = Int(c - UInt8(ord("0")))
        if n > (9223372036854775807 - d) // 10:
            return -1
        n = n * 10 + d
    return n


def parse_filter_path(raw: String, in_any: Bool) raises -> FilterPath:
    """Parses a filter path. Only `\\.` and `\\\\` escapes are permitted."""
    var b = raw.as_bytes()
    var n = len(b)
    if n == 0:
        raise Error("INVALID_FILTER: empty path")

    var parts = List[String]()
    var cur = List[UInt8]()
    var i = 0
    while i < n:
        var c = b[i]
        if c == UInt8(ord("\\")):
            if i + 1 >= n:
                raise Error("INVALID_FILTER: dangling backslash in path: " + raw)
            var next = b[i + 1]
            if next != UInt8(ord(".")) and next != UInt8(ord("\\")):
                raise Error("INVALID_FILTER: invalid escape in path: " + raw)
            cur.append(next)
            i += 2
        elif c == UInt8(ord(".")):
            if len(cur) == 0:
                raise Error("INVALID_FILTER: empty segment in path: " + raw)
            parts.append(String(unsafe_from_utf8=cur))
            cur.clear()
            i += 1
        else:
            cur.append(c)
            i += 1

    if len(cur) == 0:
        raise Error("INVALID_FILTER: empty segment in path: " + raw)
    parts.append(String(unsafe_from_utf8=cur))

    var first = parts[0]
    var is_at = first == "@"
    var is_doc_root = _is_valid_doc_root(first)

    if in_any and not is_at:
        raise Error("INVALID_FILTER: inside $any paths must start at '@': " + raw)
    if not in_any and is_at:
        raise Error("INVALID_FILTER: '@' paths are only allowed inside $any: " + raw)
    if not in_any and not is_doc_root:
        raise Error("INVALID_FILTER: unknown root '" + first + "' in path: " + raw)

    if len(parts) - 1 > FILTER_MAX_PATH_SEGMENTS:
        raise Error("INVALID_FILTER: path exceeds 16 segments after root: " + raw)

    var segs = List[FilterSegment](capacity=len(parts) - 1)
    for j in range(1, len(parts)):
        var key = parts[j]
        segs.append(FilterSegment(key, _canonical_index(key)))

    return FilterPath(raw, first, is_at, segs^)


def resolve_filter_path(
    path: FilterPath,
    doc: JsonValue,
    at_elem: Optional[JsonValue] = None,
) -> Optional[JsonValue]:
    """Resolves `path` against `doc` (or `at_elem` for `@` paths).

    Returns `None` if absent; returns `Some(JsonValue.null())` if present null.
    """
    var cur: JsonValue
    if path.is_at:
        if not at_elem:
            return None
        cur = at_elem.value().copy()
    else:
        if not doc.is_object():
            return None
        var root_idx = doc.get_index(path.root)
        if root_idx < 0:
            return None
        cur = doc._values[root_idx].copy()

    for i in range(len(path.segments)):
        var seg = path.segments[i].copy()
        if cur.is_object():
            var idx = cur.get_index(seg.key)
            if idx < 0:
                return None
            cur = cur._values[idx].copy()
        elif cur.is_array():
            if seg.index < 0 or seg.index >= len(cur._array):
                return None
            cur = cur._array[seg.index].copy()
        else:
            return None
    return cur^
