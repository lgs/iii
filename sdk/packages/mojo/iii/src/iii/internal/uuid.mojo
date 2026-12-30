# Copyright Motia LLC and/or licensed to Motia LLC under one or more
# contributor license agreements. Licensed under the Apache License 2.0.
# See LICENSE file for details.
"""UUID v4 generation and format validation."""

from .crypto.csprng import random_bytes


def _hex_digit(n: UInt8) -> UInt8:
    if n < 10:
        return UInt8(ord("0")) + n
    return UInt8(ord("a")) + (n - 10)


def _is_hex_digit(b: UInt8) -> Bool:
    return (
        (b >= UInt8(ord("0")) and b <= UInt8(ord("9")))
        or (b >= UInt8(ord("a")) and b <= UInt8(ord("f")))
        or (b >= UInt8(ord("A")) and b <= UInt8(ord("F")))
    )


def uuid_v4() raises -> String:
    """Generates a RFC 4122 version 4 UUID string (lowercase, hyphenated)."""
    var b = random_bytes(16)
    b[6] = (b[6] & 0x0F) | 0x40  # version 4
    b[8] = (b[8] & 0x3F) | 0x80  # variant 1 (10xxxxxx)

    var out = List[UInt8](capacity=36)
    for i in range(16):
        if i == 4 or i == 6 or i == 8 or i == 10:
            out.append(UInt8(ord("-")))
        out.append(_hex_digit((b[i] >> 4) & 0x0F))
        out.append(_hex_digit(b[i] & 0x0F))
    return String(unsafe_from_utf8=out)


def is_valid_uuid(s: String) -> Bool:
    """Returns True if `s` has the canonical 8-4-4-4-12 hex UUID layout."""
    var bytes = s.as_bytes()
    if len(bytes) != 36:
        return False
    for i in range(36):
        if i == 8 or i == 13 or i == 18 or i == 23:
            if bytes[i] != UInt8(ord("-")):
                return False
        elif not _is_hex_digit(bytes[i]):
            return False
    return True
