# Copyright Motia LLC and/or licensed to Motia LLC under one or more
# contributor license agreements. Licensed under the Apache License 2.0.
# See LICENSE file for details.
"""Worker connection state machine and namespace validation."""

from std.collections import Optional


enum ConnectionState(Copyable, Movable, Equatable):
    case disconnected
    case connecting
    case connected
    case reconnecting
    case closed

    def __eq__(self, other: Self) -> Bool:
        match (self, other):
            case (.disconnected, .disconnected):
                return True
            case (.connecting, .connecting):
                return True
            case (.connected, .connected):
                return True
            case (.reconnecting, .reconnecting):
                return True
            case (.closed, .closed):
                return True
            case _:
                return False


def _is_whitespace_only(s: String) -> Bool:
    var bytes = s.as_bytes()
    for i in range(len(bytes)):
        var b = bytes[i]
        if b != 0x20 and b != 0x09 and b != 0x0A and b != 0x0D:
            return False
    return True


def validate_namespace(namespace: Optional[String]) raises:
    """Rejects explicit empty or whitespace-only namespaces (engine contract)."""
    if namespace and _is_whitespace_only(namespace.value()):
        raise Error("INVALID_NAMESPACE: namespace must not be blank")
