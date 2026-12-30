# Copyright Motia LLC and/or licensed to Motia LLC under one or more
# contributor license agreements. Licensed under the Apache License 2.0.
# See LICENSE file for details.
"""OS-backed cryptographically secure random bytes (Linux & macOS)."""

from std.collections import List
from std.ffi import external_call, c_size_t, c_ssize_t, c_uint, c_int
from std.sys.info import CompilationTarget


def random_bytes(count: Int) raises -> List[UInt8]:
    """Reads `count` cryptographically secure random bytes from the OS.

    Uses `getrandom(2)` on Linux and `arc4random_buf(3)` on macOS.
    """
    var buf = List[UInt8](length=count, fill=0)
    if count <= 0:
        return buf^

    if CompilationTarget.is_linux():
        var filled = 0
        while filled < count:
            var remaining = c_size_t(count - filled)
            var ptr = buf.unsafe_ptr().unsafe_offset(filled)
            var n = external_call["getrandom", c_ssize_t](
                ptr, remaining, c_uint(0)
            )
            if n < 0:
                # Fallback to /dev/urandom if getrandom fails (e.g., restricted sandbox)
                return _read_dev_urandom(count)
            filled += Int(n)
        return buf^
    elif CompilationTarget.is_macos():
        external_call["arc4random_buf", NoneType](
            buf.unsafe_ptr(), c_size_t(count)
        )
        return buf^
    else:
        return _read_dev_urandom(count)


def _read_dev_urandom(count: Int) raises -> List[UInt8]:
    var f = open("/dev/urandom", "r")
    var data = f.read_bytes(count)
    f^.close()
    if len(data) < count:
        raise Error("failed to read enough entropy from /dev/urandom")
    return data^
