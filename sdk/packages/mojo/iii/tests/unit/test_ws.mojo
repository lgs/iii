# Copyright Motia LLC and/or licensed to Motia LLC under one or more
# contributor license agreements. Licensed under the Apache License 2.0.
# See LICENSE file for details.
"""Unit tests for iii.internal.ws (URL, framing, fragmentation, handshake)."""

from std.collections import List, Dict
from std.testing import TestSuite, assert_equal, assert_true, assert_false, assert_raises
from iii.internal.ws import (
    parse_ws_url,
    WsOpcode,
    encode_client_frame,
    decode_frame_header,
    FrameAccumulator,
    compute_accept_key,
    build_upgrade_request,
    parse_upgrade_response,
)


def test_parse_ws_url() raises:
    var u1 = parse_ws_url("ws://localhost:49134")
    assert_equal(u1.scheme, "ws")
    assert_equal(u1.host, "localhost")
    assert_equal(u1.port, UInt16(49134))
    assert_equal(u1.path_and_query, "/")
    assert_false(u1.is_tls())

    var u2 = parse_ws_url("wss://example.com/ws/channels/abc?key=xyz&dir=read")
    assert_true(u2.is_tls())
    assert_equal(u2.port, UInt16(443))
    assert_equal(u2.path_and_query, "/ws/channels/abc?key=xyz&dir=read")
    assert_equal(u2.host_header(), "example.com")


def test_frame_mask_roundtrip_and_fragmentation() raises:
    var msg = String("hello iii over mojo")
    var mask = List[UInt8]()
    mask.append(0x37)
    mask.append(0xFA)
    mask.append(0x21)
    mask.append(0x3D)

    var encoded = encode_client_frame(.text, msg.as_bytes(), True, mask.copy())
    var decoded = decode_frame_header(encoded)
    var hdr = decoded[0].copy()
    var hdr_len = decoded[1]
    assert_true(hdr.fin)
    assert_true(hdr.masked)
    assert_true(hdr.opcode == .text)
    assert_equal(hdr.payload_len, msg.byte_length())

    var unmasked = List[UInt8](capacity=hdr.payload_len)
    for i in range(hdr.payload_len):
        unmasked.append(encoded[hdr_len + i] ^ hdr.mask[i & 3])
    assert_equal(String(unsafe_from_utf8=unmasked), msg)

    # Fragmented 2-frame reassembly
    var acc = FrameAccumulator()
    var r1 = acc.push(False, .text, String("hel").as_bytes())
    assert_false(Bool(r1))
    var r2 = acc.push(True, .continuation, String("lo").as_bytes())
    assert_true(Bool(r2))
    assert_equal(r2.value().as_text(), "hello")


def test_upgrade_handshake_and_nodelay_capability() raises:
    var key = "dGhlIHNhbXBsZSBub25jZQ=="
    var accept = compute_accept_key(key)
    assert_equal(accept, "s3pPLMBiTxaQ9kYGzzhZRbK+xOo=")

    var url = parse_ws_url("ws://localhost:49134/")
    var headers = Dict[String, String]()
    headers["Authorization"] = "Bearer secret"
    var req = build_upgrade_request(url, key, headers)
    assert_true(req.startswith("GET / HTTP/1.1\r\n"))
    assert_true("Authorization: Bearer secret\r\n" in req)

    var raw_resp = (
        "HTTP/1.1 101 Switching Protocols\r\n"
        "Upgrade: websocket\r\n"
        "Connection: Upgrade\r\n"
        "Sec-WebSocket-Accept: s3pPLMBiTxaQ9kYGzzhZRbK+xOo=\r\n"
        "X-III-Capabilities: tcp-nodelay\r\n"
    )
    var parsed = parse_upgrade_response(raw_resp, key)
    assert_equal(parsed.status_code, 101)
    assert_true(parsed.supports_tcp_nodelay)

    with assert_raises():
        _ = parse_upgrade_response(raw_resp, "wrong-key==")


def main() raises:
    TestSuite.discover_tests[__functions_in_module()]().run()
