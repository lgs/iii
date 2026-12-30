# Copyright Motia LLC and/or licensed to Motia LLC under one or more
# contributor license agreements. Licensed under the Apache License 2.0.
# See LICENSE file for details.
"""Blocking TCP transport over std.experimental.net.blocking.TCPStream."""

from std.collections import List, Span, MutSpan
from std.experimental.net.blocking.tcp import TCPStream
from std.experimental.net.blocking.tcp.option import NoDelay, KeepAlive
from std.net import SocketAddr, SocketAddrV4, Ipv4Addr


def _parse_ipv4(host: String) raises -> Ipv4Addr:
    if host == "localhost":
        return Ipv4Addr.localhost
    var parts = host.split(".")
    if len(parts) != 4:
        raise Error(
            "Phase 1 TCP transport currently supports IPv4 literals and"
            " 'localhost' (DNS resolution arrives in Phase 2): "
            + host
        )
    var octets = List[UInt8](capacity=4)
    for i in range(4):
        var v = atol(String(parts[i]))
        if v < 0 or v > 255:
            raise Error("invalid IPv4 octet in host: " + host)
        octets.append(UInt8(v))
    return Ipv4Addr(octets[0], octets[1], octets[2], octets[3])


struct TcpTransport(Movable):
    var _stream: TCPStream

    def __init__(out self, host: String, port: UInt16) raises:
        var ip = _parse_ipv4(host)
        var addr = SocketAddr.v4(SocketAddrV4(ip, port))
        self._stream = TCPStream(connect=addr)

    def set_nodelay(self, enabled: Bool) raises:
        self._stream.set_option[NoDelay](enabled)

    def set_keepalive(self, enabled: Bool) raises:
        self._stream.set_option[KeepAlive](enabled)

    def read(self, buf: MutSpan[UInt8, _]) raises -> Int:
        return self._stream.read(buf)

    def read_exact(self, count: Int) raises -> List[UInt8]:
        var out = List[UInt8](length=count, fill=0)
        var got = 0
        while got < count:
            var n = self._stream.read(out[got:])
            if n <= 0:
                raise Error("unexpected EOF on TCP stream")
            got += n
        return out^

    def write_all(self, data: Span[UInt8, _]) raises:
        self._stream.write_all(data)

    def close(deinit self) raises:
        self._stream^.close()
