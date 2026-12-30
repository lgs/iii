# Copyright Motia LLC and/or licensed to Motia LLC under one or more
# contributor license agreements. Licensed under the Apache License 2.0.
# See LICENSE file for details.
"""Compact RFC 8259 JSON serializer."""

from std.collections import List
from .value import JsonValue


def _hex_lower(n: UInt8) -> UInt8:
    if n < 10:
        return UInt8(ord("0")) + n
    return UInt8(ord("a")) + (n - 10)


def write_json_string(mut out: List[UInt8], s: String):
    """Appends a quoted and escaped JSON string to `out`."""
    out.append(UInt8(ord("\"")))
    var bytes = s.as_bytes()
    for i in range(len(bytes)):
        var b = bytes[i]
        if b == UInt8(ord("\"")):
            out.append(UInt8(ord("\\")))
            out.append(UInt8(ord("\"")))
        elif b == UInt8(ord("\\")):
            out.append(UInt8(ord("\\")))
            out.append(UInt8(ord("\\")))
        elif b == 0x08:
            out.append(UInt8(ord("\\")))
            out.append(UInt8(ord("b")))
        elif b == 0x0C:
            out.append(UInt8(ord("\\")))
            out.append(UInt8(ord("f")))
        elif b == 0x0A:
            out.append(UInt8(ord("\\")))
            out.append(UInt8(ord("n")))
        elif b == 0x0D:
            out.append(UInt8(ord("\\")))
            out.append(UInt8(ord("r")))
        elif b == 0x09:
            out.append(UInt8(ord("\\")))
            out.append(UInt8(ord("t")))
        elif b < 0x20:
            out.append(UInt8(ord("\\")))
            out.append(UInt8(ord("u")))
            out.append(UInt8(ord("0")))
            out.append(UInt8(ord("0")))
            out.append(_hex_lower((b >> 4) & 0x0F))
            out.append(_hex_lower(b & 0x0F))
        else:
            out.append(b)
    out.append(UInt8(ord("\"")))


def _append_ascii(mut out: List[UInt8], text: String):
    var bytes = text.as_bytes()
    for i in range(len(bytes)):
        out.append(bytes[i])


def _write_value(mut out: List[UInt8], v: JsonValue):
    match v.kind:
        case .null:
            _append_ascii(out, "null")
        case .bool:
            if v._bool:
                _append_ascii(out, "true")
            else:
                _append_ascii(out, "false")
        case .int:
            _append_ascii(out, String(v._int))
        case .float:
            if v._raw_number.byte_length() > 0:
                _append_ascii(out, v._raw_number)
            else:
                _append_ascii(out, String(v._float))
        case .string:
            write_json_string(out, v._str)
        case .array:
            out.append(UInt8(ord("[")))
            for i in range(len(v._array)):
                if i > 0:
                    out.append(UInt8(ord(",")))
                _write_value(out, v._array[i])
            out.append(UInt8(ord("]")))
        case .object:
            out.append(UInt8(ord("{")))
            for i in range(len(v._keys)):
                if i > 0:
                    out.append(UInt8(ord(",")))
                write_json_string(out, v._keys[i])
                out.append(UInt8(ord(":")))
                _write_value(out, v._values[i])
            out.append(UInt8(ord("}")))


def to_json(v: JsonValue) -> String:
    """Encodes `v` as a compact RFC 8259 JSON string."""
    var out = List[UInt8]()
    _write_value(out, v)
    return String(unsafe_from_utf8=out)
