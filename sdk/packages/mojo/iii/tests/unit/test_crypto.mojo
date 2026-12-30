# Copyright Motia LLC and/or licensed to Motia LLC under one or more
# contributor license agreements. Licensed under the Apache License 2.0.
# See LICENSE file for details.
"""Unit tests for iii.internal.crypto and iii.internal.uuid."""

from std.base64 import b64encode
from std.testing import TestSuite, assert_equal, assert_true, assert_false
from iii.internal.crypto.sha1 import sha1_string
from iii.internal.crypto.csprng import random_bytes
from iii.internal.uuid import uuid_v4, is_valid_uuid


def test_sha1_rfc6455_vector() raises:
    # RFC 6455 §4.2.2 canonical test vector
    var key = "dGhlIHNhbXBsZSBub25jZQ==258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
    var digest = sha1_string(key)
    assert_equal(len(digest), 20)
    assert_equal(b64encode(digest), "s3pPLMBiTxaQ9kYGzzhZRbK+xOo=")


def test_csprng_and_uuid_v4() raises:
    var b1 = random_bytes(16)
    var b2 = random_bytes(16)
    assert_equal(len(b1), 16)
    assert_equal(len(b2), 16)
    var u1 = uuid_v4()
    var u2 = uuid_v4()
    assert_true(is_valid_uuid(u1))
    assert_true(is_valid_uuid(u2))
    assert_true(u1 != u2)
    assert_false(is_valid_uuid("not-a-uuid"))


def main() raises:
    TestSuite.discover_tests[__functions_in_module()]().run()
