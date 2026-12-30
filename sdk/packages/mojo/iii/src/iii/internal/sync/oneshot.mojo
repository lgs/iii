# Copyright Motia LLC and/or licensed to Motia LLC under one or more
# contributor license agreements. Licensed under the Apache License 2.0.
# See LICENSE file for details.
"""Single-shot reply slot for pending RPC invocations."""

from std.collections import Optional
from std.experimental.sync import Mutex


struct OneshotSlot[T: Copyable & Deinitable]:
    """Thread-safe single-value slot resolved once by the reader thread."""

    var _value: Mutex[Optional[Self.T]]

    def __init__(out self):
        self._value = Mutex[Optional[Self.T]](None)

    def resolve(mut self, var value: Self.T) -> Bool:
        var lock_guard = self._value.lock()
        if lock_guard[]:
            return False
        lock_guard[] = value^
        return True

    def take(mut self) -> Optional[Self.T]:
        var lock_guard = self._value.lock()
        if not lock_guard[]:
            return None
        var out = lock_guard[].value().copy()
        lock_guard[] = None
        return out^

    def is_resolved(mut self) -> Bool:
        var lock_guard = self._value.lock()
        return Bool(lock_guard[])
