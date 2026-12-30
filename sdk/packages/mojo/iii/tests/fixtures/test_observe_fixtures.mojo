# Copyright Motia LLC and/or licensed to Motia LLC under one or more
# contributor license agreements. Licensed under the Apache License 2.0.
# See LICENSE file for details.
"""Golden round-trip tests against sdk/fixtures/protocol/observe/*.json."""

from std.collections import List
from std.os import listdir
from std.testing import TestSuite, assert_true, assert_false, assert_equal
from iii.protocol import decode_message, encode_message
from iii.internal.json import parse_json, to_json, json_equal


comptime FIXTURE_DIR: String = "../../../fixtures/protocol/observe"


def _is_engine_only(name: String) -> Bool:
    return (
        name == "registerfunction-v1-owner.json"
        or name == "registerfunction-v1-not-observable.json"
    )


def test_all_observe_protocol_fixtures_roundtrip() raises:
    var entries = listdir(FIXTURE_DIR)
    var checked = 0
    var skipped_engine_only = 0
    for i in range(len(entries)):
        var name = String(entries[i])
        if not name.endswith(".json"):
            continue
        if _is_engine_only(name):
            skipped_engine_only += 1
            continue
        var path = FIXTURE_DIR + "/" + name
        var f = open(path, "r")
        var raw = f.read()
        f^.close()

        var original = parse_json(raw)
        var msg = decode_message(raw)
        var reencoded_str = encode_message(msg)
        var reencoded = parse_json(reencoded_str)

        if name.startswith("registerfunction"):
            assert_false(
                reencoded.has_key("observe"),
                "registerfunction must never emit 'observe': " + name,
            )

        if not json_equal(original, reencoded):
            raise Error(
                "fixture round-trip mismatch in "
                + name
                + "\n  expected: "
                + to_json(original)
                + "\n  actual:   "
                + reencoded_str
            )
        checked += 1

    assert_equal(skipped_engine_only, 2)
    assert_true(checked >= 42)
    print("Round-tripped", checked, "observe protocol fixtures (skipped", skipped_engine_only, "engine-only)")


def main() raises:
    TestSuite.discover_tests[__functions_in_module()]().run()
