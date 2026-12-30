# Copyright Motia LLC and/or licensed to Motia LLC under one or more
# contributor license agreements. Licensed under the Apache License 2.0.
# See LICENSE file for details.
"""Top-level Phase 1 test runner (replaces deprecated `mojo test`)."""

from std.testing import TestSuite
from unit.test_json import (
    test_primitives_and_escaping,
    test_key_order_independent_equality,
    test_null_vs_absent,
    test_rejects_invalid_json,
)
from unit.test_crypto import (
    test_sha1_rfc6455_vector,
    test_csprng_and_uuid_v4,
)
from unit.test_sync import (
    test_bounded_queue_fifo_and_capacity,
    test_oneshot_slot_single_resolution,
    test_pthread_spawn_and_join,
)
from unit.test_ws import (
    test_parse_ws_url,
    test_frame_mask_roundtrip_and_fragmentation,
    test_upgrade_handshake_and_nodelay_capability,
)
from unit.test_protocol import (
    test_null_result_vs_absent,
    test_matched_empty_vs_absent,
    test_lenient_additive_fields,
    test_unknown_enum_roundtrip,
    test_registerfunction_never_emits_observe,
)
from fixtures.test_observe_fixtures import (
    test_all_observe_protocol_fixtures_roundtrip,
)


def main() raises:
    var suite = TestSuite()
    suite.test[test_primitives_and_escaping]()
    suite.test[test_key_order_independent_equality]()
    suite.test[test_null_vs_absent]()
    suite.test[test_rejects_invalid_json]()
    suite.test[test_sha1_rfc6455_vector]()
    suite.test[test_csprng_and_uuid_v4]()
    suite.test[test_bounded_queue_fifo_and_capacity]()
    suite.test[test_oneshot_slot_single_resolution]()
    suite.test[test_pthread_spawn_and_join]()
    suite.test[test_parse_ws_url]()
    suite.test[test_frame_mask_roundtrip_and_fragmentation]()
    suite.test[test_upgrade_handshake_and_nodelay_capability]()
    suite.test[test_null_result_vs_absent]()
    suite.test[test_matched_empty_vs_absent]()
    suite.test[test_lenient_additive_fields]()
    suite.test[test_unknown_enum_roundtrip]()
    suite.test[test_registerfunction_never_emits_observe]()
    suite.test[test_all_observe_protocol_fixtures_roundtrip]()
    suite^.run()
