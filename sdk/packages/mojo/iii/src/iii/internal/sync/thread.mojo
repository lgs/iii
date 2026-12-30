# Copyright Motia LLC and/or licensed to Motia LLC under one or more
# contributor license agreements. Licensed under the Apache License 2.0.
# See LICENSE file for details.
"""Thin POSIX thread spawn/join helpers over libpthread."""

from std.ffi import external_call, c_int, c_size_t
from std.memory import Pointer


comptime PthreadEntry = def(Int) abi(.c) thin -> Int


struct ThreadHandle(Copyable, Movable):
    """Opaque handle to a spawned pthread."""

    var _raw: c_size_t

    def __init__(out self, raw: c_size_t = 0):
        self._raw = raw

    def is_valid(self) -> Bool:
        return self._raw != 0


def spawn_pthread(entry: PthreadEntry, arg_addr: Int) raises -> ThreadHandle:
    """Spawns a POSIX thread running `entry(arg_addr)`."""
    var tid: c_size_t = 0
    var null_ptr: Int = 0
    var rc = external_call["pthread_create", c_int](
        Pointer(to=tid), null_ptr, entry, arg_addr
    )
    if rc != 0:
        raise Error("pthread_create failed with code " + String(rc))
    return ThreadHandle(tid)


def join_pthread(handle: ThreadHandle) raises:
    """Joins a previously spawned POSIX thread."""
    if not handle.is_valid():
        return
    var null_ptr: Int = 0
    var rc = external_call["pthread_join", c_int](handle._raw, null_ptr)
    if rc != 0:
        raise Error("pthread_join failed with code " + String(rc))
