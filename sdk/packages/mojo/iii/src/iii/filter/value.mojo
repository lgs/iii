# Copyright Motia LLC and/or licensed to Motia LLC under one or more
# contributor license agreements. Licensed under the Apache License 2.0.
# See LICENSE file for details.
"""Filter value semantics, limits, encoded-size check, and JSON text guard."""

from std.collections import List
from std.math import abs, isnan, isinf
from std.ffi import external_call, c_int
from iii.internal.json import JsonValue, JsonKind


comptime FILTER_MAX_DEPTH: Int = 8
comptime FILTER_MAX_NODES: Int = 64
comptime FILTER_MAX_SET_ITEMS: Int = 256
comptime FILTER_MAX_PATH_SEGMENTS: Int = 16
comptime FILTER_MAX_ENCODED_BYTES: Int = 8192
comptime FILTER_MAX_SAFE_LITERAL: Int64 = 9007199254740992  # 2^53
comptime FILTER_MAX_SAFE_LITERAL_F64: Float64 = 9007199254740992.0
comptime FILTER_MAX_LITERAL_DEPTH: Int = 32
comptime FILTER_MAX_JSON_DEPTH: Int = 120


def json_as_number_f64(v: JsonValue) -> Tuple[Float64, Bool]:
    """Converts a JSON number to Float64. Booleans are NOT numbers; NaN/Inf -> False."""
    if v.kind == .int:
        return (Float64(v._int), True)
    if v.kind == .float:
        if isnan(v._float) or isinf(v._float):
            return (0.0, False)
        return (v._float, True)
    return (0.0, False)


def filter_json_equal(a: JsonValue, b: JsonValue) -> Bool:
    """Filter-language JSON deep equality (numbers as IEEE-754 double, -0 == 0)."""
    var a_num = json_as_number_f64(a)
    var b_num = json_as_number_f64(b)
    if a_num[1] or b_num[1]:
        return a_num[1] and b_num[1] and a_num[0] == b_num[0]

    if a.kind != b.kind:
        return False
    match a.kind:
        case .null:
            return True
        case .bool:
            return a._bool == b._bool
        case .string:
            return a._str == b._str
        case .array:
            if len(a._array) != len(b._array):
                return False
            for i in range(len(a._array)):
                if not filter_json_equal(a._array[i], b._array[i]):
                    return False
            return True
        case .object:
            if len(a._keys) != len(b._keys):
                return False
            for i in range(len(a._keys)):
                var idx = b.get_index(a._keys[i])
                if idx < 0:
                    return False
                if not filter_json_equal(a._values[i], b._values[idx]):
                    return False
            return True
        case _:
            return False


def string_cmp_codepoints(a: String, b: String) -> Int:
    """Compares two valid UTF-8 strings by Unicode code-point order (byte order)."""
    var ab = a.as_bytes()
    var bb = b.as_bytes()
    var n = len(ab)
    if len(bb) < n:
        n = len(bb)
    for i in range(n):
        if ab[i] < bb[i]:
            return -1
        if ab[i] > bb[i]:
            return 1
    if len(ab) < len(bb):
        return -1
    if len(ab) > len(bb):
        return 1
    return 0


def _encoded_string_len(s: String) -> Int:
    var b = s.as_bytes()
    var n = 2
    for i in range(len(b)):
        var c = b[i]
        if (
            c == UInt8(ord("\""))
            or c == UInt8(ord("\\"))
            or c == 0x08
            or c == 0x0C
            or c == 0x0A
            or c == 0x0D
            or c == 0x09
        ):
            n += 2
        elif c < 0x20:
            n += 6
        else:
            n += 1
    return n


def _has_float_marker(s: String) -> Bool:
    var b = s.as_bytes()
    for i in range(len(b)):
        if b[i] == UInt8(ord(".")) or b[i] == UInt8(ord("e")) or b[i] == UInt8(ord("E")):
            return True
    return False


def _canonical_number_len(v: JsonValue) -> Int:
    if v.kind == .int:
        return String(v._int).byte_length()
    var f = v._float
    if f == 0.0:
        # Preserve "-0" vs "0"
        if v._raw_number.startswith("-"):
            return 2
        return 1
    # Use raw parsed length if no redundant trailing fractional zeros,
    # otherwise format canonically as JS/JSON.stringify does.
    var raw = v._raw_number
    if raw.byte_length() > 0 and not _has_float_marker(raw):
        return raw.byte_length()
    var af = abs(f)
    # Exact integer float (e.g. 1.0, 2.00, 1e0, 1e15) encodes as integer digits
    if af < 1e21 and af >= 1.0:
        var trunc = Float64(Int64(f))
        if trunc == f:
            return String(Int64(f)).byte_length()
    # Strip trailing zeros after decimal point for simple decimals (e.g. 1.50 -> 1.5)
    if raw.byte_length() > 0:
        var rb = raw.as_bytes()
        var has_exp = False
        var dot_pos = -1
        for i in range(len(rb)):
            if rb[i] == UInt8(ord(".")):
                dot_pos = i
            elif rb[i] == UInt8(ord("e")) or rb[i] == UInt8(ord("E")):
                has_exp = True
        if dot_pos >= 0 and not has_exp:
            var end = len(rb)
            while end > dot_pos + 1 and rb[end - 1] == UInt8(ord("0")):
                end -= 1
            if end == dot_pos + 1:
                return dot_pos
            return end
        return raw.byte_length()
    return String(f).byte_length()


def _add_encoded_len(v: JsonValue, mut total: Int, limit: Int) -> Bool:
    match v.kind:
        case .null:
            total += 4
        case .bool:
            if v._bool:
                total += 4
            else:
                total += 5
        case .int:
            total += _canonical_number_len(v)
        case .float:
            total += _canonical_number_len(v)
        case .string:
            total += _encoded_string_len(v._str)
        case .array:
            total += 2
            for i in range(len(v._array)):
                if i > 0:
                    total += 1
                if not _add_encoded_len(v._array[i], total, limit):
                    return False
        case .object:
            total += 2
            for i in range(len(v._keys)):
                if i > 0:
                    total += 1
                total += _encoded_string_len(v._keys[i]) + 1
                if not _add_encoded_len(v._values[i], total, limit):
                    return False
    return total <= limit


def fits_encoded_json(v: JsonValue, limit: Int = FILTER_MAX_ENCODED_BYTES) -> Bool:
    """Returns True if compact UTF-8 JSON encoding of `v` is <= `limit` bytes."""
    var total = 0
    return _add_encoded_len(v, total, limit)


def _is_valid_utf8(data: Span[UInt8, _]) -> Bool:
    var i = 0
    var n = len(data)
    while i < n:
        var b0 = data[i]
        if b0 < 0x80:
            i += 1
        elif (b0 & 0xE0) == 0xC0:
            if i + 1 >= n or b0 < 0xC2:
                return False
            if (data[i + 1] & 0xC0) != 0x80:
                return False
            i += 2
        elif (b0 & 0xF0) == 0xE0:
            if i + 2 >= n:
                return False
            var b1 = data[i + 1]
            var b2 = data[i + 2]
            if (b1 & 0xC0) != 0x80 or (b2 & 0xC0) != 0x80:
                return False
            if b0 == 0xE0 and b1 < 0xA0:
                return False
            if b0 == 0xED and b1 >= 0xA0:
                return False
            i += 3
        elif (b0 & 0xF8) == 0xF0:
            if i + 3 >= n or b0 > 0xF4:
                return False
            var b1 = data[i + 1]
            var b2 = data[i + 2]
            var b3 = data[i + 3]
            if (b1 & 0xC0) != 0x80 or (b2 & 0xC0) != 0x80 or (b3 & 0xC0) != 0x80:
                return False
            if b0 == 0xF0 and b1 < 0x90:
                return False
            if b0 == 0xF4 and b1 >= 0x90:
                return False
            i += 4
        else:
            return False
    return True


def _parse_hex4(data: Span[UInt8, _], start: Int) -> Int:
    var v = 0
    for i in range(4):
        var b = data[start + i]
        var d: Int
        if b >= 0x30 and b <= 0x39:
            d = Int(b - 0x30)
        elif b >= 0x61 and b <= 0x66:
            d = Int(b - 0x61 + 10)
        elif b >= 0x41 and b <= 0x46:
            d = Int(b - 0x41 + 10)
        else:
            return -1
        v = (v << 4) | d
    return v


def check_filter_text(raw: String) raises:
    """Rejects invalid UTF-8, lone UTF-16 surrogates, and nesting > FILTER_MAX_JSON_DEPTH."""
    var data = raw.as_bytes()
    if not _is_valid_utf8(data):
        raise Error("INVALID_FILTER: a filter must be valid UTF-8")
    var in_string = False
    var pending_high = False
    var depth = 0
    var i = 0
    var n = len(data)
    while i < n:
        var c = data[i]
        if not in_string:
            if c == UInt8(ord("\"")):
                in_string = True
            elif c == UInt8(ord("{")) or c == UInt8(ord("[")):
                depth += 1
                if depth > FILTER_MAX_JSON_DEPTH:
                    raise Error(
                        "INVALID_FILTER: the filter nests more than 120 arrays"
                        " / objects"
                    )
            elif c == UInt8(ord("}")) or c == UInt8(ord("]")):
                depth -= 1
            i += 1
            continue

        if c == UInt8(ord("\"")):
            if pending_high:
                raise Error("INVALID_FILTER: lone UTF-16 surrogate in string")
            in_string = False
            i += 1
        elif c == UInt8(ord("\\")):
            if i + 1 >= n:
                return
            if data[i + 1] != UInt8(ord("u")) or i + 5 >= n:
                if pending_high:
                    raise Error("INVALID_FILTER: lone UTF-16 surrogate in string")
                i += 2
                continue
            var code = _parse_hex4(data, i + 2)
            if code < 0:
                return
            if code >= 0xD800 and code <= 0xDBFF:
                if pending_high:
                    raise Error("INVALID_FILTER: lone UTF-16 surrogate in string")
                pending_high = True
            elif code >= 0xDC00 and code <= 0xDFFF:
                if not pending_high:
                    raise Error("INVALID_FILTER: lone UTF-16 surrogate in string")
                pending_high = False
            else:
                if pending_high:
                    raise Error("INVALID_FILTER: lone UTF-16 surrogate in string")
            i += 6
        else:
            if pending_high:
                raise Error("INVALID_FILTER: lone UTF-16 surrogate in string")
            i += 1
