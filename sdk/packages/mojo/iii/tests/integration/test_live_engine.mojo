# Copyright Motia LLC and/or licensed to Motia LLC under one or more
# contributor license agreements. Licensed under the Apache License 2.0.
# See LICENSE file for details.
"""Live integration tests against a running `iii` engine (ws://)."""

from std.atomic import Atomic, Ordering
from std.collections import Optional
from std.memory import Pointer
from std.os import getenv
from std.time import sleep
from std.testing import TestSuite, assert_equal, assert_true, assert_false, assert_raises
from iii import Client, ClientOptions, InvocationContext
from iii.internal.json import JsonValue
from iii.internal.sync import spawn_pthread, join_pthread


def _addr() -> String:
    var v = getenv("III_TEST_ADDR", "")
    if v.byte_length() > 0:
        return v
    return "ws://127.0.0.1:49197"


def _handle_add(
    ctx: InvocationContext, payload: JsonValue
) raises -> Optional[JsonValue]:
    var a = payload.get_int("a").or_else(Int64(0))
    var b = payload.get_int("b").or_else(Int64(0))
    return JsonValue.from_int(a + b)


def _handle_null(
    ctx: InvocationContext, payload: JsonValue
) raises -> Optional[JsonValue]:
    return JsonValue.null()


def _handle_error(
    ctx: InvocationContext, payload: JsonValue
) raises -> Optional[JsonValue]:
    raise Error("BOOM from mojo handler")


def _handle_echo(
    ctx: InvocationContext, payload: JsonValue
) raises -> Optional[JsonValue]:
    return payload.copy()


struct _ServerState:
    var ready: Atomic[Int32]
    var void_seen: Atomic[Int32]
    var failed: Atomic[Int32]
    var requests_to_serve: Int

    def __init__(out self, requests_to_serve: Int):
        self.ready = Atomic[Int32](0)
        self.void_seen = Atomic[Int32](0)
        self.failed = Atomic[Int32](0)
        self.requests_to_serve = requests_to_serve


def _run_server_thread(arg_addr: Int) abi(.c) -> Int:
    var state = Pointer[_ServerState, MutAnyOrigin](unsafe_from_address=arg_addr)
    try:
        var opts = ClientOptions(worker_name="mojo-server")
        var server = Client(_addr(), opts^)
        server.connect()
        server.register_function("mojo::math::add", _handle_add)
        server.register_function("mojo::echo::null", _handle_null)
        server.register_function("mojo::echo::error", _handle_error)
        server.register_function("mojo::void::ping", _handle_echo)
        state[].ready.store(1)
        server.serve_n(state[].requests_to_serve)
        server.close()
    except e:
        print("server thread error:", e)
        state[].failed.store(1)
        state[].ready.store(1)
    return 0


def _run_reattach_server_thread(arg_addr: Int) abi(.c) -> Int:
    var state = Pointer[_ServerState, MutAnyOrigin](unsafe_from_address=arg_addr)
    try:
        var opts = ClientOptions(worker_name="mojo-reattach-worker")
        var server = Client(_addr(), opts^)
        server.connect()
        server.register_function("mojo::reattach::echo", _handle_echo)
        if not server.worker_id or not server.reattach_token:
            raise Error("missing worker_id or reattach_token before reconnect")

        # Exercise Reattach + registration replay against the live engine
        server.reconnect()
        if not server.worker_id:
            raise Error("missing worker_id after reconnect")
        if server.state != .connected:
            raise Error("server not connected after reconnect")

        state[].ready.store(1)
        server.serve_n(1)
        server.close()
    except e:
        print("reattach server thread error:", e)
        state[].failed.store(1)
        state[].ready.store(1)
    return 0


def _wait_ready(ref state: _ServerState) raises:
    for _ in range(200):
        if state.ready.load() != 0:
            return
        sleep(0.025)
    raise Error("timed out waiting for server thread ready")


def test_register_worker_and_ws_ping() raises:
    var client = Client(_addr(), ClientOptions(worker_name="mojo-ping-test"))
    client.connect()
    assert_true(client.state == .connected)
    assert_true(Bool(client.worker_id))
    assert_true(client.worker_id.value().byte_length() > 0)
    assert_true(Bool(client.reattach_token))
    assert_true(client.supports_observe_v2())

    # Send a WebSocket Ping control frame and verify the engine responds without closing
    client.send_ws_ping()
    client.send_protocol_ping()
    # Confirm connection is still usable via built-in engine::functions::list
    var list_res = client.call("engine::functions::list", JsonValue.object())
    assert_true(Bool(list_res))
    client.close()
    assert_true(client.state == .closed)


def test_two_workers_call_null_error_void() raises:
    var s = _ServerState(requests_to_serve=4)
    var th = spawn_pthread(_run_server_thread, Int(Pointer(to=s)))
    _wait_ready(s)
    assert_equal(s.failed.load(), Int32(0))

    var caller = Client(_addr(), ClientOptions(worker_name="mojo-caller"))
    caller.connect()

    # 1. Request/response call
    var add_payload = JsonValue.object()
    add_payload.set("a", JsonValue.from_int(19))
    add_payload.set("b", JsonValue.from_int(23))
    var add_res = caller.call("mojo::math::add", add_payload)
    assert_true(Bool(add_res))
    assert_equal(add_res.value().as_int(), Int64(42))

    # 2. Explicit null result preserved (distinct from absent)
    var null_res = caller.call("mojo::echo::null", JsonValue.object())
    assert_true(Bool(null_res))
    assert_true(null_res.value().is_null())

    # 3. Remote handler error propagated
    var got_boom = False
    try:
        _ = caller.call("mojo::echo::error", JsonValue.object())
    except e:
        var msg = String(e)
        got_boom = "BOOM" in msg
    assert_true(got_boom)

    # 4. Fire-and-forget void call
    caller.call_void("mojo::void::ping", JsonValue.from_string("ping!"))

    join_pthread(th)
    assert_equal(s.failed.load(), Int32(0))
    caller.close()


def test_reattach_and_replay() raises:
    var s = _ServerState(requests_to_serve=1)
    var th = spawn_pthread(_run_reattach_server_thread, Int(Pointer(to=s)))
    _wait_ready(s)
    assert_equal(s.failed.load(), Int32(0))

    var caller = Client(_addr(), ClientOptions(worker_name="mojo-reattach-caller"))
    caller.connect()

    var payload = JsonValue.object()
    payload.set("ok", JsonValue.from_bool(True))
    payload.set("via", JsonValue.from_string("reattach"))
    var res = caller.call("mojo::reattach::echo", payload)
    assert_true(Bool(res))
    assert_equal(res.value().get_string("via").value(), "reattach")

    join_pthread(th)
    assert_equal(s.failed.load(), Int32(0))
    caller.close()


def main() raises:
    TestSuite.discover_tests[__functions_in_module()]().run()
