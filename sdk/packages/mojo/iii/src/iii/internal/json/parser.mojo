# Copyright Motia LLC and/or licensed to Motia LLC under one or more
# contributor license agreements. Licensed under the Apache License 2.0.
# See LICENSE file for details.
"""Strict RFC 8259 JSON parser."""

from std.collections import List
from .value import JsonValue


comptime MAX_PARSE_DEPTH: Int = 256


struct JsonParseError(Copyable, Movable, Writable):
    var message: String
    var offset: Int

    def __init__(out self, message: String, offset: Int):
        self.message = message
        self.offset = offset

    def write_to[W: Writer](self, mut writer: W):
        writer.write("JSON parse error at byte ", self.offset, ": ", self.message)


def _is_ws(b: UInt8) -> Bool:
    return b == 0x20 or b == 0x09 or b == 0x0A or b == 0x0D


def _is_digit(b: UInt8) -> Bool:
    return b >= 0x30 and b <= 0x39


def _hex_value(b: UInt8) raises -> UInt32:
    if b >= 0x30 and b <= 0x39:
        return UInt32(b - 0x30)
    if b >= 0x61 and b <= 0x66:
        return UInt32(b - 0x61 + 10)
    if b >= 0x41 and b <= 0x46:
        return UInt32(b - 0x41 + 10)
    raise Error("invalid hex digit in \\u escape")


def _append_utf8(mut out: List[UInt8], cp: UInt32) raises:
    if cp <= 0x7F:
        out.append(UInt8(cp))
    elif cp <= 0x7FF:
        out.append(UInt8(0xC0 | (cp >> 6)))
        out.append(UInt8(0x80 | (cp & 0x3F)))
    elif cp <= 0xFFFF:
        out.append(UInt8(0xE0 | (cp >> 12)))
        out.append(UInt8(0x80 | ((cp >> 6) & 0x3F)))
        out.append(UInt8(0x80 | (cp & 0x3F)))
    elif cp <= 0x10FFFF:
        out.append(UInt8(0xF0 | (cp >> 18)))
        out.append(UInt8(0x80 | ((cp >> 12) & 0x3F)))
        out.append(UInt8(0x80 | ((cp >> 6) & 0x3F)))
        out.append(UInt8(0x80 | (cp & 0x3F)))
    else:
        raise Error("Unicode code point out of range")


struct _Parser:
    var data: List[UInt8]
    var pos: Int
    var depth: Int

    def __init__(out self, text: String):
        var span = text.as_bytes()
        self.data = List[UInt8](capacity=len(span))
        for i in range(len(span)):
            self.data.append(span[i])
        self.pos = 0
        self.depth = 0

    def _skip_ws(mut self):
        while self.pos < len(self.data) and _is_ws(self.data[self.pos]):
            self.pos += 1

    def _fail(self, msg: String) raises:
        raise Error("JSON parse error at byte " + String(self.pos) + ": " + msg)

    def _peek(self) -> UInt8:
        return self.data[self.pos]

    def parse_value(mut self) raises -> JsonValue:
        self._skip_ws()
        if self.pos >= len(self.data):
            self._fail("unexpected end of input")
        var b = self._peek()
        if b == UInt8(ord("{")):
            return self._parse_object()
        if b == UInt8(ord("[")):
            return self._parse_array()
        if b == UInt8(ord("\"")):
            return JsonValue.from_string(self._parse_string())
        if b == UInt8(ord("t")):
            self._expect_literal("true")
            return JsonValue.from_bool(True)
        if b == UInt8(ord("f")):
            self._expect_literal("false")
            return JsonValue.from_bool(False)
        if b == UInt8(ord("n")):
            self._expect_literal("null")
            return JsonValue.null()
        if b == UInt8(ord("-")) or _is_digit(b):
            return self._parse_number()
        self._fail("unexpected character")
        return JsonValue.null()

    def _expect_literal(mut self, lit: String) raises:
        var bytes = lit.as_bytes()
        if self.pos + len(bytes) > len(self.data):
            self._fail("expected " + lit)
        for i in range(len(bytes)):
            if self.data[self.pos + i] != bytes[i]:
                self._fail("expected " + lit)
        self.pos += len(bytes)

    def _read_hex4(mut self) raises -> UInt32:
        if self.pos + 4 > len(self.data):
            self._fail("incomplete \\u escape")
        var v = (
            (_hex_value(self.data[self.pos]) << 12)
            | (_hex_value(self.data[self.pos + 1]) << 8)
            | (_hex_value(self.data[self.pos + 2]) << 4)
            | _hex_value(self.data[self.pos + 3])
        )
        self.pos += 4
        return v

    def _parse_string(mut self) raises -> String:
        if self.pos >= len(self.data) or self.data[self.pos] != UInt8(ord("\"")):
            self._fail("expected '\"'")
        self.pos += 1
        var out = List[UInt8]()
        while self.pos < len(self.data):
            var b = self.data[self.pos]
            self.pos += 1
            if b == UInt8(ord("\"")):
                return String(unsafe_from_utf8=out)
            if b < 0x20:
                self._fail("unescaped control character in string")
            if b == UInt8(ord("\\")):
                if self.pos >= len(self.data):
                    self._fail("unterminated escape sequence")
                var esc = self.data[self.pos]
                self.pos += 1
                if esc == UInt8(ord("\"")):
                    out.append(UInt8(ord("\"")))
                elif esc == UInt8(ord("\\")):
                    out.append(UInt8(ord("\\")))
                elif esc == UInt8(ord("/")):
                    out.append(UInt8(ord("/")))
                elif esc == UInt8(ord("b")):
                    out.append(0x08)
                elif esc == UInt8(ord("f")):
                    out.append(0x0C)
                elif esc == UInt8(ord("n")):
                    out.append(0x0A)
                elif esc == UInt8(ord("r")):
                    out.append(0x0D)
                elif esc == UInt8(ord("t")):
                    out.append(0x09)
                elif esc == UInt8(ord("u")):
                    var cp = self._read_hex4()
                    if cp >= 0xD800 and cp <= 0xDBFF:
                        if (
                            self.pos + 2 <= len(self.data)
                            and self.data[self.pos] == UInt8(ord("\\"))
                            and self.data[self.pos + 1] == UInt8(ord("u"))
                        ):
                            self.pos += 2
                            var low = self._read_hex4()
                            if low < 0xDC00 or low > 0xDFFF:
                                self._fail("invalid low surrogate")
                            var combined = (
                                0x10000
                                + ((cp - 0xD800) << 10)
                                + (low - 0xDC00)
                            )
                            _append_utf8(out, combined)
                        else:
                            self._fail("unpaired high surrogate")
                    elif cp >= 0xDC00 and cp <= 0xDFFF:
                        self._fail("unexpected low surrogate")
                    else:
                        _append_utf8(out, cp)
                else:
                    self._fail("invalid escape sequence")
            else:
                out.append(b)
        self._fail("unterminated string")
        return ""

    def _parse_number(mut self) raises -> JsonValue:
        var start = self.pos
        var is_float = False
        if self.data[self.pos] == UInt8(ord("-")):
            self.pos += 1
        if self.pos >= len(self.data) or not _is_digit(self.data[self.pos]):
            self._fail("invalid number")
        if self.data[self.pos] == UInt8(ord("0")):
            self.pos += 1
            if self.pos < len(self.data) and _is_digit(self.data[self.pos]):
                self._fail("leading zero in number")
        else:
            while self.pos < len(self.data) and _is_digit(self.data[self.pos]):
                self.pos += 1

        if self.pos < len(self.data) and self.data[self.pos] == UInt8(ord(".")):
            is_float = True
            self.pos += 1
            if self.pos >= len(self.data) or not _is_digit(self.data[self.pos]):
                self._fail("expected digit after '.'")
            while self.pos < len(self.data) and _is_digit(self.data[self.pos]):
                self.pos += 1

        if self.pos < len(self.data) and (
            self.data[self.pos] == UInt8(ord("e"))
            or self.data[self.pos] == UInt8(ord("E"))
        ):
            is_float = True
            self.pos += 1
            if self.pos < len(self.data) and (
                self.data[self.pos] == UInt8(ord("+"))
                or self.data[self.pos] == UInt8(ord("-"))
            ):
                self.pos += 1
            if self.pos >= len(self.data) or not _is_digit(self.data[self.pos]):
                self._fail("expected digit in exponent")
            while self.pos < len(self.data) and _is_digit(self.data[self.pos]):
                self.pos += 1

        var raw_bytes = List[UInt8](capacity=self.pos - start)
        for i in range(start, self.pos):
            raw_bytes.append(self.data[i])
        var raw = String(unsafe_from_utf8=raw_bytes)

        if is_float or raw == "-0":
            return JsonValue.from_float(atof(raw), raw)
        try:
            var iv = Int64(atol(raw))
            return JsonValue.from_int(iv)
        except:
            return JsonValue.from_float(atof(raw), raw)

    def _parse_array(mut self) raises -> JsonValue:
        self.depth += 1
        if self.depth > MAX_PARSE_DEPTH:
            self._fail("max nesting depth exceeded")
        self.pos += 1  # '['
        var arr = JsonValue.array()
        self._skip_ws()
        if self.pos < len(self.data) and self.data[self.pos] == UInt8(ord("]")):
            self.pos += 1
            self.depth -= 1
            return arr^
        while True:
            var item = self.parse_value()
            arr.push(item^)
            self._skip_ws()
            if self.pos >= len(self.data):
                self._fail("unterminated array")
            var sep = self.data[self.pos]
            if sep == UInt8(ord("]")):
                self.pos += 1
                self.depth -= 1
                return arr^
            if sep != UInt8(ord(",")):
                self._fail("expected ',' or ']' in array")
            self.pos += 1

    def _parse_object(mut self) raises -> JsonValue:
        self.depth += 1
        if self.depth > MAX_PARSE_DEPTH:
            self._fail("max nesting depth exceeded")
        self.pos += 1  # '{'
        var obj = JsonValue.object()
        self._skip_ws()
        if self.pos < len(self.data) and self.data[self.pos] == UInt8(ord("}")):
            self.pos += 1
            self.depth -= 1
            return obj^
        while True:
            self._skip_ws()
            var key = self._parse_string()
            self._skip_ws()
            if (
                self.pos >= len(self.data)
                or self.data[self.pos] != UInt8(ord(":"))
            ):
                self._fail("expected ':' after object key")
            self.pos += 1
            var val = self.parse_value()
            obj.set(key, val^)
            self._skip_ws()
            if self.pos >= len(self.data):
                self._fail("unterminated object")
            var sep = self.data[self.pos]
            if sep == UInt8(ord("}")):
                self.pos += 1
                self.depth -= 1
                return obj^
            if sep != UInt8(ord(",")):
                self._fail("expected ',' or '}' in object")
            self.pos += 1


def parse_json(text: String) raises -> JsonValue:
    """Parses a complete RFC 8259 JSON document into a `JsonValue`."""
    var p = _Parser(text)
    var val = p.parse_value()
    p._skip_ws()
    if p.pos != len(p.data):
        p._fail("trailing characters after JSON value")
    return val^
