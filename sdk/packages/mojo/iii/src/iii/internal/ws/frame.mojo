# Copyright Motia LLC and/or licensed to Motia LLC under one or more
# contributor license agreements. Licensed under the Apache License 2.0.
# See LICENSE file for details.
"""RFC 6455 frame encoding, decoding, masking, and fragmentation reassembly."""

from std.collections import List, Span
from iii.constants import MAX_WS_FRAME_BYTES, MAX_WS_MESSAGE_BYTES
from iii.internal.crypto.csprng import random_bytes


enum WsOpcode(Copyable, Movable, Equatable):
    case continuation
    case text
    case binary
    case close
    case ping
    case pong

    def code(self) -> UInt8:
        match self:
            case .continuation:
                return 0x0
            case .text:
                return 0x1
            case .binary:
                return 0x2
            case .close:
                return 0x8
            case .ping:
                return 0x9
            case .pong:
                return 0xA

    @staticmethod
    def from_byte(raw: UInt8) raises -> WsOpcode:
        if raw == 0x0:
            return .continuation
        if raw == 0x1:
            return .text
        if raw == 0x2:
            return .binary
        if raw == 0x8:
            return .close
        if raw == 0x9:
            return .ping
        if raw == 0xA:
            return .pong
        raise Error("unsupported WebSocket opcode: " + String(raw))

    def __eq__(self, other: Self) -> Bool:
        return self.code() == other.code()


struct FrameHeader(Copyable, Movable):
    var fin: Bool
    var opcode: WsOpcode
    var masked: Bool
    var payload_len: Int
    var mask: List[UInt8]

    def __init__(
        out self,
        fin: Bool,
        opcode: WsOpcode,
        masked: Bool,
        payload_len: Int,
        var mask: List[UInt8],
    ):
        self.fin = fin
        self.opcode = opcode
        self.masked = masked
        self.payload_len = payload_len
        self.mask = mask^


struct WsFrame(Copyable, Movable):
    var opcode: WsOpcode
    var payload: List[UInt8]

    def __init__(out self, opcode: WsOpcode, var payload: List[UInt8]):
        self.opcode = opcode
        self.payload = payload^

    def as_text(self) -> String:
        return String(unsafe_from_utf8=self.payload)


def encode_client_frame(
    opcode: WsOpcode,
    payload: Span[UInt8, _],
    fin: Bool = True,
    fixed_mask: Optional[List[UInt8]] = None,
) raises -> List[UInt8]:
    """Encodes a masked RFC 6455 client frame."""
    var n = len(payload)
    if n > MAX_WS_FRAME_BYTES:
        raise Error("WebSocket frame exceeds MAX_WS_FRAME_BYTES")

    var mask: List[UInt8]
    if fixed_mask:
        mask = fixed_mask.value().copy()
        if len(mask) != 4:
            raise Error("WebSocket mask must be 4 bytes")
    else:
        mask = random_bytes(4)

    var out = List[UInt8](capacity=n + 14)
    var b0 = opcode.code()
    if fin:
        b0 |= 0x80
    out.append(b0)

    if n <= 125:
        out.append(UInt8(0x80 | n))
    elif n <= 65535:
        out.append(UInt8(0x80 | 126))
        out.append(UInt8((n >> 8) & 0xFF))
        out.append(UInt8(n & 0xFF))
    else:
        out.append(UInt8(0x80 | 127))
        var u = UInt64(n)
        for shift in range(56, -1, -8):
            out.append(UInt8((u >> UInt64(shift)) & 0xFF))

    for i in range(4):
        out.append(mask[i])
    for i in range(n):
        out.append(payload[i] ^ mask[i & 3])
    return out^


def decode_frame_header(header_bytes: Span[UInt8, _]) raises -> Tuple[FrameHeader, Int]:
    """Decodes an RFC 6455 frame header from a buffer.

    Returns `(FrameHeader, header_byte_count)`. Raises if incomplete or exceeds
    `MAX_WS_FRAME_BYTES`.
    """
    if len(header_bytes) < 2:
        raise Error("incomplete WebSocket frame header")
    var b0 = header_bytes[0]
    var b1 = header_bytes[1]
    var fin = (b0 & 0x80) != 0
    var opcode = WsOpcode.from_byte(b0 & 0x0F)
    var masked = (b1 & 0x80) != 0
    var len7 = Int(b1 & 0x7F)
    var pos = 2
    var payload_len = len7

    if len7 == 126:
        if len(header_bytes) < pos + 2:
            raise Error("incomplete 16-bit WebSocket payload length")
        payload_len = (Int(header_bytes[pos]) << 8) | Int(header_bytes[pos + 1])
        pos += 2
    elif len7 == 127:
        if len(header_bytes) < pos + 8:
            raise Error("incomplete 64-bit WebSocket payload length")
        var v: UInt64 = 0
        for i in range(8):
            v = (v << 8) | UInt64(header_bytes[pos + i])
        if (v >> 63) != 0:
            raise Error("invalid WebSocket 64-bit payload length (MSB set)")
        payload_len = Int(v)
        pos += 8

    if payload_len > MAX_WS_FRAME_BYTES:
        raise Error("WebSocket frame exceeds MAX_WS_FRAME_BYTES")

    var mask = List[UInt8]()
    if masked:
        if len(header_bytes) < pos + 4:
            raise Error("incomplete WebSocket masking key")
        for i in range(4):
            mask.append(header_bytes[pos + i])
        pos += 4

    return (FrameHeader(fin, opcode, masked, payload_len, mask^), pos)


struct FrameAccumulator(Copyable, Movable):
    """Reassembles fragmented RFC 6455 data frames up to MAX_WS_MESSAGE_BYTES."""

    var _active: Bool
    var _opcode: WsOpcode
    var _buf: List[UInt8]

    def __init__(out self):
        self._active = False
        self._opcode = .text
        self._buf = List[UInt8]()

    def push(
        mut self, fin: Bool, opcode: WsOpcode, payload: Span[UInt8, _]
    ) raises -> Optional[WsFrame]:
        if opcode == .continuation:
            if not self._active:
                raise Error("unexpected WebSocket continuation frame")
            if len(self._buf) + len(payload) > MAX_WS_MESSAGE_BYTES:
                self._active = False
                self._buf.clear()
                raise Error("WebSocket message exceeds MAX_WS_MESSAGE_BYTES")
            for i in range(len(payload)):
                self._buf.append(payload[i])
            if fin:
                var done = WsFrame(self._opcode, self._buf.copy())
                self._active = False
                self._buf.clear()
                return done^
            return None

        if len(payload) > MAX_WS_MESSAGE_BYTES:
            raise Error("WebSocket message exceeds MAX_WS_MESSAGE_BYTES")

        if fin:
            var copy_payload = List[UInt8](capacity=len(payload))
            for i in range(len(payload)):
                copy_payload.append(payload[i])
            return WsFrame(opcode, copy_payload^)

        if self._active:
            raise Error("received new data frame while fragmented message open")
        self._active = True
        self._opcode = opcode
        self._buf.clear()
        for i in range(len(payload)):
            self._buf.append(payload[i])
        return None
