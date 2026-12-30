# Copyright Motia LLC and/or licensed to Motia LLC under one or more
# contributor license agreements. Licensed under the Apache License 2.0.
# See LICENSE file for details.
"""Pure-Mojo SHA-1 implementation (FIPS 180-4).

Used exclusively for computing RFC 6455 `Sec-WebSocket-Accept` handshake digests.
Do NOT use for password hashing or digital signatures.
"""

from std.collections import List, Span


@always_inline
def _rotl32(x: UInt32, n: UInt32) -> UInt32:
    return (x << n) | (x >> (UInt32(32) - n))


@always_inline
def _load_be32(data: List[UInt8], offset: Int) -> UInt32:
    return (
        (UInt32(data[offset]) << 24)
        | (UInt32(data[offset + 1]) << 16)
        | (UInt32(data[offset + 2]) << 8)
        | UInt32(data[offset + 3])
    )


def sha1(input: Span[UInt8, _]) -> List[UInt8]:
    """Computes the 20-byte SHA-1 digest of `input`."""
    var msg = List[UInt8](capacity=len(input) + 72)
    for i in range(len(input)):
        msg.append(input[i])

    var bit_len = UInt64(len(input)) * 8
    msg.append(0x80)
    while (len(msg) % 64) != 56:
        msg.append(0x00)

    # Append big-endian 64-bit length in bits
    for shift in range(56, -1, -8):
        msg.append(UInt8((bit_len >> UInt64(shift)) & 0xFF))

    var h0: UInt32 = 0x67452301
    var h1: UInt32 = 0xEFCDAB89
    var h2: UInt32 = 0x98BADCFE
    var h3: UInt32 = 0x10325476
    var h4: UInt32 = 0xC3D2E1F0

    var w = List[UInt32](length=80, fill=0)

    var block_offset = 0
    while block_offset < len(msg):
        for i in range(16):
            w[i] = _load_be32(msg, block_offset + i * 4)
        for i in range(16, 80):
            w[i] = _rotl32(w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16], 1)

        var a = h0
        var b = h1
        var c = h2
        var d = h3
        var e = h4

        for i in range(80):
            var f: UInt32
            var k: UInt32
            if i < 20:
                f = (b & c) | ((~b) & d)
                k = 0x5A827999
            elif i < 40:
                f = b ^ c ^ d
                k = 0x6ED9EBA1
            elif i < 60:
                f = (b & c) | (b & d) | (c & d)
                k = 0x8F1BBCDC
            else:
                f = b ^ c ^ d
                k = 0xCA62C1D6

            var temp = _rotl32(a, 5) + f + e + k + w[i]
            e = d
            d = c
            c = _rotl32(b, 30)
            b = a
            a = temp

        h0 += a
        h1 += b
        h2 += c
        h3 += d
        h4 += e
        block_offset += 64

    var digest = List[UInt8](capacity=20)
    var words = [h0, h1, h2, h3, h4]
    for idx in range(5):
        var word = words[idx]
        digest.append(UInt8((word >> 24) & 0xFF))
        digest.append(UInt8((word >> 16) & 0xFF))
        digest.append(UInt8((word >> 8) & 0xFF))
        digest.append(UInt8(word & 0xFF))
    return digest^


def sha1_string(text: String) -> List[UInt8]:
    """Computes the 20-byte SHA-1 digest of a UTF-8 string."""
    return sha1(text.as_bytes())
