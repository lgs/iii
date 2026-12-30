# Copyright Motia LLC and/or licensed to Motia LLC under one or more
# contributor license agreements. Licensed under the Apache License 2.0.
# See LICENSE file for details.
"""Minimal ws:// / wss:// URL parser for iii engine and channel endpoints."""


struct WsUrl(Copyable, Movable):
    var scheme: String
    var host: String
    var port: UInt16
    var path_and_query: String

    def __init__(
        out self,
        scheme: String,
        host: String,
        port: UInt16,
        path_and_query: String,
    ):
        self.scheme = scheme
        self.host = host
        self.port = port
        self.path_and_query = path_and_query

    def is_tls(self) -> Bool:
        return self.scheme == "wss"

    def host_header(self) -> String:
        if (self.scheme == "ws" and self.port == 80) or (
            self.scheme == "wss" and self.port == 443
        ):
            return self.host
        return self.host + ":" + String(self.port)


def _slice_str(text: String, start: Int, end: Int) -> String:
    var src = text.as_bytes()
    var out = List[UInt8](capacity=end - start)
    for i in range(start, end):
        out.append(src[i])
    return String(unsafe_from_utf8=out)


def parse_ws_url(raw: String) raises -> WsUrl:
    """Parses `ws://host[:port][/path[?query]]` (or `wss://...`)."""
    var scheme: String
    var default_port: UInt16
    var rest_start: Int
    if raw.startswith("ws://"):
        scheme = "ws"
        default_port = 80
        rest_start = 5
    elif raw.startswith("wss://"):
        scheme = "wss"
        default_port = 443
        rest_start = 6
    else:
        raise Error("WebSocket URL must start with ws:// or wss://: " + raw)

    var bytes = raw.as_bytes()
    var total = len(bytes)
    var slash_pos = total
    for i in range(rest_start, total):
        var b = bytes[i]
        if b == UInt8(ord("/")) or b == UInt8(ord("?")):
            slash_pos = i
            break

    var authority = _slice_str(raw, rest_start, slash_pos)
    var path_and_query = "/"
    if slash_pos < total:
        if bytes[slash_pos] == UInt8(ord("?")):
            path_and_query = "/" + _slice_str(raw, slash_pos, total)
        else:
            path_and_query = _slice_str(raw, slash_pos, total)

    if authority.byte_length() == 0:
        raise Error("WebSocket URL is missing host: " + raw)

    var host = authority
    var port = default_port
    var auth_bytes = authority.as_bytes()
    var colon_pos = -1
    for i in range(len(auth_bytes) - 1, -1, -1):
        if auth_bytes[i] == UInt8(ord(":")):
            colon_pos = i
            break
    if colon_pos >= 0:
        host = _slice_str(authority, 0, colon_pos)
        var port_str = _slice_str(authority, colon_pos + 1, len(auth_bytes))
        var parsed = atol(port_str)
        if parsed <= 0 or parsed > 65535:
            raise Error("WebSocket port out of range: " + port_str)
        port = UInt16(parsed)

    return WsUrl(scheme, host, port, path_and_query)
