# Copyright Motia LLC and/or licensed to Motia LLC under one or more
# contributor license agreements. Licensed under the Apache License 2.0.
# See LICENSE file for details.
"""Unit tests for iii.internal.sync (BoundedQueue, OneshotSlot, pthread)."""

from std.memory import Pointer
from std.testing import TestSuite, assert_equal, assert_true, assert_false
from iii.internal.sync import BoundedQueue, OneshotSlot, spawn_pthread, join_pthread


def _worker_increment(arg_addr: Int) abi(.c) -> Int:
    var p = Pointer[Int, MutAnyOrigin](unsafe_from_address=arg_addr)
    p[] += 41
    return 0


def test_bounded_queue_fifo_and_capacity() raises:
    var q = BoundedQueue[String](capacity=2)
    assert_true(q.try_push(String("a")))
    assert_true(q.try_push(String("b")))
    assert_false(q.try_push(String("c")))
    assert_equal(q.size(), 2)
    assert_equal(q.try_pop().value(), "a")
    assert_equal(q.try_pop().value(), "b")
    assert_false(Bool(q.try_pop()))
    assert_equal(q.size(), 0)


def test_oneshot_slot_single_resolution() raises:
    var slot = OneshotSlot[String]()
    assert_false(slot.is_resolved())
    assert_false(Bool(slot.take()))
    assert_true(slot.resolve(String("ok")))
    assert_false(slot.resolve(String("dup")))
    assert_true(slot.is_resolved())
    assert_equal(slot.take().value(), "ok")
    assert_false(Bool(slot.take()))


def test_pthread_spawn_and_join() raises:
    var value: Int = 1
    var addr = Int(Pointer(to=value))
    var handle = spawn_pthread(_worker_increment, addr)
    assert_true(handle.is_valid())
    join_pthread(handle)
    assert_equal(value, 42)


def main() raises:
    TestSuite.discover_tests[__functions_in_module()]().run()
