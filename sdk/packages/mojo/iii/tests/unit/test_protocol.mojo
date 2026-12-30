# Copyright Motia LLC and/or licensed to Motia LLC under one or more
# contributor license agreements. Licensed under the Apache License 2.0.
# See LICENSE file for details.
"""Unit tests for iii.protocol edge cases."""

from std.testing import TestSuite, assert_equal, assert_true, assert_false
from iii.protocol import decode_message, encode_message, Message
from iii.internal.json import parse_json, json_equal


def test_null_result_vs_absent() raises:
    var raw_null = '{"type":"invocationresult","invocation_id":"1","function_id":"state::get","result":null}'
    var m1 = decode_message(raw_null)
    assert_true(Bool(m1.result))
    assert_true(m1.result.value().is_null())
    assert_true(json_equal(parse_json(raw_null), parse_json(encode_message(m1))))

    var raw_absent = '{"type":"invocationresult","invocation_id":"1","function_id":"state::set"}'
    var m2 = decode_message(raw_absent)
    assert_false(Bool(m2.result))
    assert_true(json_equal(parse_json(raw_absent), parse_json(encode_message(m2))))


def test_matched_empty_vs_absent() raises:
    var raw_empty = '{"type":"invocationresult","invocation_id":"1","function_id":"orders::create","matched":[]}'
    var m1 = decode_message(raw_empty)
    assert_true(Bool(m1.matched))
    assert_equal(len(m1.matched.value()), 0)
    assert_true(json_equal(parse_json(raw_empty), parse_json(encode_message(m1))))

    var raw_absent = '{"type":"invocationresult","invocation_id":"1","function_id":"orders::create"}'
    var m2 = decode_message(raw_absent)
    assert_false(Bool(m2.matched))


def test_lenient_additive_fields() raises:
    var raw = '{"type":"invocationresult","invocation_id":"1","function_id":"f","matched":"oops","delivered":"yes"}'
    var m = decode_message(raw)
    assert_true(Bool(m.matched))
    assert_equal(len(m.matched.value()), 0)
    assert_false(m.delivered)

    var raw_wr = '{"type":"workerregistered","worker_id":"w1","features":["observe.v2",123,true]}'
    var wr = decode_message(raw_wr)
    assert_equal(len(wr.features), 1)
    assert_equal(wr.features[0], "observe.v2")


def test_unknown_enum_roundtrip() raises:
    var raw = '{"type":"observerstatechanged","id":"x","state":"future_state","fires":3}'
    var m = decode_message(raw)
    assert_equal(m.state.value().wire, "future_state")
    assert_true(json_equal(parse_json(raw), parse_json(encode_message(m))))


def test_registerfunction_never_emits_observe() raises:
    var m = Message("registerfunction")
    m.id = String("orders::create")
    var out = parse_json(encode_message(m))
    assert_false(out.has_key("observe"))
    assert_false(out.has_key("private"))
    assert_false(out.has_key("observable"))


def main() raises:
    TestSuite.discover_tests[__functions_in_module()]().run()
