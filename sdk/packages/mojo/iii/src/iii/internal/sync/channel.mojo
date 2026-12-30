# Copyright Motia LLC and/or licensed to Motia LLC under one or more
# contributor license agreements. Licensed under the Apache License 2.0.
# See LICENSE file for details.
"""Thread-safe FIFO queue replacing Go channels for Phase 1."""

from std.collections import Deque, Optional
from std.experimental.sync import Mutex


struct BoundedQueue[T: Copyable & Deinitable]:
    """Mutex-guarded FIFO queue with optional capacity limit (0 = unbounded)."""

    var _data: Mutex[Deque[Self.T]]
    var _capacity: Int

    def __init__(out self, capacity: Int = 0):
        self._data = Mutex[Deque[Self.T]](Deque[Self.T]())
        self._capacity = capacity

    def try_push(mut self, var item: Self.T) -> Bool:
        var lock_guard = self._data.lock()
        if self._capacity > 0 and len(lock_guard[]) >= self._capacity:
            return False
        lock_guard[].append(item^)
        return True

    def try_pop(mut self) -> Optional[Self.T]:
        var lock_guard = self._data.lock()
        if len(lock_guard[]) == 0:
            return None
        try:
            return lock_guard[].popleft()
        except:
            return None

    def size(mut self) -> Int:
        var lock_guard = self._data.lock()
        return len(lock_guard[])
