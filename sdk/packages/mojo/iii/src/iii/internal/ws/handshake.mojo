# Copyright Motia LLC and/or licensed to Motia LLC under one or more
# contributor license agreements. Licensed under the Apache License 2.0.
# See LICENSE file for details.
"""RFC 6455 HTTP/1.1 Upgrade handshake builder and response validator."""

from std.base64 import b64encode
from std.collections import List, Dict
from iii.constants import (
    ENGINE_CAPABILITIES_HEADER,
    ENGINE_CAPABILITY_TCP_NODELAY,
)
from iii.internal.crypto.sha1 import sha1_string
from iii.internal.crypto.csprng import random_bytes
from .url import WsUrl


comptime WS_MAGIC_GUID: String = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"


struct UpgradeResponse(Copyable, Movable):
    var status_code: Int
    var supports_tcp_nodelay: Bool
    var headers: Dict[String, String]

    def __init__(
        out self,
        status_code: Int,
        supports_tcp_nodelay: Bool,
        var headers: Dict[String, String],
    ):
        self.status_code = status_code
        self.supports_tcp_nodelay = supports_tcp_nodelay
        self.headers = headers^


def compute_accept_key(sec_key: String) -> String:
    """Computes the RFC 6455 `Sec-WebSocket-Accept` header value."""
    var digest = sha1_string(sec_key + WS_MAGIC_GUID)
    return b64encode(digest)


def generate_ws_key() raises -> String:
    return b64encode(random_bytes(16))


def build_upgrade_request(
    url: WsUrl,
    sec_key: String,
    extra_headers: Dict[String, String],
) -> String:
    var req = "GET " + url.path_and_query + " HTTP/1.1\r\n"
    req += "Host: " + url.host_header() + "\r\n"
    req += "Upgrade: websocket\r\n"
    req += "Connection: Upgrade\r\n"
    req += "Sec-WebSocket-Key: " + sec_key + "\r\n"
    req += "Sec-WebSocket-Version: 13\r\n"
    for entry in extra_headers.items():
        req += entry.key + ": " + entry.value + "\r\n"
    req += "\r\n"
    return req


def _ascii_lower(s: String) -> String:
    var src = s.as_bytes()
    var out = List[UInt8](capacity=len(src))
    for i in range(len(src)):
        var b = src[i]
        if b >= UInt8(ord("A")) and b <= UInt8(ord("Z")):
            out.append(b + 32)
        else:
            out.append(b)
    return String(unsafe_from_utf8=out)


def _trim_ascii(s: String) -> String:
    var src = s.as_bytes()
    var lo = 0
    var hi = len(src)
    while lo < hi and (
        src[lo] == 0x20 or src[lo] == 0x09 or src[lo] == 0x0D or src[lo] == 0x0A
    ):
        lo += 1
    while hi > lo and (
        src[hi - 1] == 0x20
        or src[hi - 1] == 0x09
        or src[hi - 1] == 0x0D
        or src[hi - 1] == 0x0A
    ):
        hi -= 1
    var out = List[UInt8](capacity=hi - lo)
    for i in range(lo, hi):
        out.append(src[i])
    return String(unsafe_from_utf8=out)


def _contains_token(csv: String, token: String) -> Bool:
    var lower_csv = _ascii_lower(csv)
    var lower_tok = _ascii_lower(token)
    var parts = lower_csv.split(",")
    for i in range(len(parts)):
        if _trim_ascii(String(parts[i])) == lower_tok:
            return True
    return False


def parse_upgrade_response(
    raw_headers: String,
    expected_key: String,
) raises -> UpgradeResponse:
    """Validates an HTTP/1.1 101 Switching Protocols response."""
    var lines = raw_headers.split("\r\n")
    if len(lines) == 0:
        raise Error("empty HTTP Upgrade response")

    var status_parts = String(lines[0]).split(" ")
    if len(status_parts) < 2:
        raise Error("malformed HTTP status line: " + String(lines[0]))
    var status_code = Int(atol(String(status_parts[1])))
    if status_code != 101:
        raise Error(
            "expected HTTP 101 Switching Protocols, got " + String(status_code)
        )

    var headers = Dict[String, String]()
    for i in range(1, len(lines)):
        var line = String(lines[i])
        if line.byte_length() == 0:
            continue
        var lb = line.as_bytes()
        var colon = -1
        for j in range(len(lb)):
            if lb[j] == UInt8(ord(":")):
                colon = j
                break
        if colon < 0:
            continue
        var k_bytes = List[UInt8](capacity=colon)
        for j in range(colon):
            k_bytes.append(lb[j])
        var v_bytes = List[UInt8](capacity=len(lb) - colon - 1)
        for j in range(colon + 1, len(lb)):
            v_bytes.append(lb[j])
        var k = _ascii_lower(_trim_ascii(String(unsafe_from_utf8=k_bytes)))
        var v = _trim_ascii(String(unsafe_from_utf8=v_bytes))
        headers[k] = v

    var expected_accept = compute_accept_key(expected_key)
    var actual_accept = headers.get("sec-websocket-accept", "")
    if actual_accept != expected_accept:
        raise Error(
            "invalid Sec-WebSocket-Accept header: expected "
            + expected_accept
            + ", got "
            + actual_accept
        )

    var caps = headers.get(ENGINE_CAPABILITIES_HEADER, "")
    var nodelay = _contains_token(caps, ENGINE_CAPABILITY_TCP_NODELAY)
    return UpgradeResponse(status_code, nodelay, headers^)
