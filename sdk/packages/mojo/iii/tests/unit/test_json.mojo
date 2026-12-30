# Copyright Motia LLC and/or licensed to Motia LLC under one or more
# contributor license agreements. Licensed under the Apache License 2.0.
# See LICENSE file for details.
"""Unit tests for iii.internal.json."""

from std.testing import TestSuite, assert_equal, assert_true, assert_false, assert_raises
from iii.internal.json import JsonValue, parse_json, to_json, json_equal


def test_primitives_and_escaping() raises:
    var v = parse_json("{\"a\":1,\"b\":true,\"c\":null,\"d\":\"hi\\n\\\"\\\\\\u00e9\",\"e\":12.75,\"f\":-0.0}")
    assert_true(v.is_object())
    assert_equal(v.get_int("a").value(), Int64(1))
    assert_equal(v.get_bool("b").value(), True)
    assert_true(v.has_key("c"))
    assert_true(v.get("c").value().is_null())
    assert_false(v.has_key("missing"))
    assert_equal(v.get_string("d").value(), "hi\n\"\\\u00e9")
    assert_equal(v.get_float("e").value(), 12.75)

    var rt = parse_json(to_json(v))
    assert_true(json_equal(v, rt))


def test_key_order_independent_equality() raises:
    var a = parse_json("{\"x\":1,\"y\":[2,3]}")
    var b = parse_json("{\"y\":[2,3],\"x\":1}")
    assert_true(json_equal(a, b))
    var c = parse_json("{\"x\":1,\"y\":[2,4]}")
    assert_false(json_equal(a, c))


def test_null_vs_absent() raises:
    var with_null = parse_json("{\"result\":null}")
    var absent = parse_json("{}")
    assert_true(with_null.has_key("result"))
    assert_false(absent.has_key("result"))
    assert_false(json_equal(with_null, absent))


def test_rejects_invalid_json() raises:
    with assert_raises():
        _ = parse_json("{bad}")
    with assert_raises():
        _ = parse_json("01")
    with assert_raises():
        _ = parse_json("{\"a\":1} trailing")


def main() raises:
    TestSuite.discover_tests[__functions_in_module()]().run()
