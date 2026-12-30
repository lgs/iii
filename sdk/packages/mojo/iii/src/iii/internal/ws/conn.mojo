# Copyright Motia LLC and/or licensed to Motia LLC under one or more
# contributor license agreements. Licensed under the Apache License 2.0.
# See LICENSE file for details.
"""Pure-Mojo RFC 6455 WebSocket client connection (ws://)."""

from std.collections import List, Dict, Optional
from std.experimental.sync import Mutex
from .url import parse_ws_url
from .transport import TcpTransport
from .handshake import (
    generate_ws_key,
    build_upgrade_request,
    parse_upgrade_response,
)
from .frame import (
    WsOpcode,
    WsFrame,
    encode_client_frame,
    decode_frame_header,
    FrameAccumulator,
)


struct WsConn(Movable):
    """RFC 6455 WebSocket connection supporting text, binary, ping/pong, close."""

    var _transport: TcpTransport
    var _acc: FrameAccumulator
    var _closed: Bool
    var supports_tcp_nodelay: Bool

    def __init__(
        out self,
        var transport: TcpTransport,
        supports_tcp_nodelay: Bool,
    ):
        self._transport = transport^
        self._acc = FrameAccumulator()
        self._closed = False
        self.supports_tcp_nodelay = supports_tcp_nodelay

    @staticmethod
    def connect(
        url_str: String,
        extra_headers: Dict[String, String] = Dict[String, String](),
    ) raises -> WsConn:
        var url = parse_ws_url(url_str)
        if url.is_tls():
            raise Error(
                "wss:// TLS transport is scheduled for Phase 2 (optional"
                " OwnedDLHandle binding to libssl); use ws:// in Phase 1"
            )

        var transport = TcpTransport(url.host, url.port)
        var sec_key = generate_ws_key()
        var req = build_upgrade_request(url, sec_key, extra_headers)
        transport.write_all(req.as_bytes())

        # Read HTTP response headers until "\r\n\r\n"
        var hdr_bytes = List[UInt8]()
        var one = List[UInt8](length=1, fill=0)
        var max_hdr = 64 * 1024
        while len(hdr_bytes) < max_hdr:
            var n = transport.read(one)
            if n <= 0:
                raise Error("EOF during WebSocket HTTP Upgrade handshake")
            hdr_bytes.append(one[0])
            var k = len(hdr_bytes)
            if (
                k >= 4
                and hdr_bytes[k - 4] == 0x0D
                and hdr_bytes[k - 3] == 0x0A
                and hdr_bytes[k - 2] == 0x0D
                and hdr_bytes[k - 1] == 0x0A
            ):
                break

        var resp = parse_upgrade_response(
            String(unsafe_from_utf8=hdr_bytes), sec_key
        )
        # Only disable Nagle when the engine advertises TCP_NODELAY support (MOT-5377)
        if resp.supports_tcp_nodelay:
            transport.set_nodelay(True)
        transport.set_keepalive(True)
        return WsConn(transport^, resp.supports_tcp_nodelay)

    def send_text(self, text: String) raises:
        var frame = encode_client_frame(.text, text.as_bytes())
        self._transport.write_all(frame)

    def send_binary(self, data: List[UInt8]) raises:
        var frame = encode_client_frame(.binary, data)
        self._transport.write_all(frame)

    def send_ping(self, payload: List[UInt8] = List[UInt8]()) raises:
        var frame = encode_client_frame(.ping, payload)
        self._transport.write_all(frame)

    def send_pong(self, payload: List[UInt8]) raises:
        var frame = encode_client_frame(.pong, payload)
        self._transport.write_all(frame)

    def _read_single_frame(self) raises -> Tuple[Bool, WsOpcode, List[UInt8]]:
        var buf = self._transport.read_exact(2)
        var len7 = Int(buf[1] & 0x7F)
        var masked = (buf[1] & 0x80) != 0
        var extra = 0
        if len7 == 126:
            extra += 2
        elif len7 == 127:
            extra += 8
        if masked:
            extra += 4
        if extra > 0:
            var more = self._transport.read_exact(extra)
            for i in range(len(more)):
                buf.append(more[i])

        var decoded = decode_frame_header(buf)
        var hdr = decoded[0].copy()
        var payload = self._transport.read_exact(hdr.payload_len)
        if hdr.masked:
            for i in range(len(payload)):
                payload[i] ^= hdr.mask[i & 3]
        return (hdr.fin, hdr.opcode, payload^)

    def recv(mut self) raises -> Optional[WsFrame]:
        """Reads the next complete data frame (text/binary).

        Automatically responds to Ping frames with Pong. Returns None on Close.
        """
        while not self._closed:
            var raw = self._read_single_frame()
            var fin = raw[0]
            var opcode = raw[1]
            var payload = raw[2].copy()
            if opcode == .ping:
                self.send_pong(payload)
                continue
            if opcode == .pong:
                continue
            if opcode == .close:
                self._closed = True
                return None
            var msg = self._acc.push(fin, opcode, payload)
            if msg:
                return msg.value().copy()
        return None

    def close(deinit self, code: UInt16 = 1000) raises:
        if not self._closed:
            var body = List[UInt8](capacity=2)
            body.append(UInt8((code >> 8) & 0xFF))
            body.append(UInt8(code & 0xFF))
            try:
                var frame = encode_client_frame(.close, body)
                self._transport.write_all(frame)
            except:
                pass
        self._transport^.close()
