# Copyright Motia LLC and/or licensed to Motia LLC under one or more
# contributor license agreements. Licensed under the Apache License 2.0.
# See LICENSE file for details.
"""Wire-level constants and capability flags for the iii engine protocol."""

comptime SDK_RUNTIME: String = "mojo"
comptime SDK_VERSION: String = "0.1.0"
comptime DEFAULT_ENGINE_ADDRESS: String = "ws://localhost:49134"
comptime DEFAULT_NAMESPACE: String = "default"

# WebSocket listener transport limits (engine/src/workers/worker/mod.rs)
comptime MAX_WS_FRAME_BYTES: Int = 16 * 1024 * 1024  # 16 MiB
comptime MAX_WS_MESSAGE_BYTES: Int = 64 * 1024 * 1024  # 64 MiB

# Capability header advertised on worker HTTP Upgrade responses (MOT-5377)
comptime ENGINE_CAPABILITIES_HEADER: String = "x-iii-capabilities"
comptime ENGINE_CAPABILITY_TCP_NODELAY: String = "tcp-nodelay"

# Engine & worker feature flags (engine/src/protocol.rs)
comptime FEATURE_OBSERVE_V1: String = "observe.v1"
comptime FEATURE_OBSERVE_V2: String = "observe.v2"
comptime FEATURE_OBSERVE_CAPTURE: String = "observe.capture"
comptime FEATURE_LOCAL_DISPATCH_V1: String = "local-dispatch.v1"
comptime FEATURE_LARGE_MESSAGES_V1: String = "large-messages.v1"

# Built-in function IDs
comptime FN_WORKERS_REGISTER: String = "engine::workers::register"
comptime FN_CHANNELS_CREATE: String = "engine::channels::create"

# Worker registration rejection codes
comptime CODE_WORKER_NAMESPACE_CONFLICT: String = "WORKER_NAMESPACE_CONFLICT"
comptime CODE_FUNCTION_NAMESPACE_CONFLICT: String = "FUNCTION_NAMESPACE_CONFLICT"
comptime CODE_NAMESPACE_FORBIDDEN: String = "NAMESPACE_FORBIDDEN"
comptime CODE_INVALID_NAMESPACE: String = "INVALID_NAMESPACE"

# Observe error codes, state reasons, and drop reasons (protocol.md §4)
comptime CODE_UNSUPPORTED: String = "UNSUPPORTED"
comptime CODE_INVALID_ARGS: String = "INVALID_ARGS"
comptime CODE_INVALID_ARGS_FORMAT: String = "INVALID_ARGS_FORMAT"
comptime CODE_INVALID_FILTER: String = "INVALID_FILTER"
comptime CODE_INVALID_FILTER_PATH: String = "INVALID_FILTER_PATH"
comptime CODE_NOT_OBSERVABLE: String = "NOT_OBSERVABLE"
comptime CODE_FORBIDDEN: String = "FORBIDDEN"
comptime CODE_SELF_TARGET: String = "SELF_TARGET"
comptime CODE_LIMIT_EXCEEDED: String = "LIMIT_EXCEEDED"
comptime CODE_OBSERVER_ID_CONFLICT: String = "OBSERVER_ID_CONFLICT"
comptime CODE_OWNER_TIMEOUT: String = "OWNER_TIMEOUT"
comptime CODE_OBSERVE_REJECTED: String = "OBSERVE_REJECTED"

comptime CODE_OBSERVER_NOT_FOUND: String = "OBSERVER_NOT_FOUND"
comptime CODE_NOT_FUNCTION_OWNER: String = "NOT_FUNCTION_OWNER"
comptime CODE_OBSERVER_NOT_ACTIVE: String = "OBSERVER_NOT_ACTIVE"
comptime CODE_OVERFLOW: String = "OVERFLOW"
comptime CODE_LOOP_GUARD: String = "LOOP_GUARD"

comptime CODE_OWNER_UNAVAILABLE: String = "OWNER_UNAVAILABLE"
comptime CODE_TARGET_UNAVAILABLE: String = "TARGET_UNAVAILABLE"
comptime CODE_OBSERVER_DISCONNECTED: String = "OBSERVER_DISCONNECTED"
comptime CODE_EXPIRED: String = "EXPIRED"
comptime CODE_MAX_FIRES: String = "MAX_FIRES"
comptime CODE_UNOBSERVED: String = "UNOBSERVED"

comptime CODE_INACTIVE: String = "INACTIVE"
comptime CODE_REPORTER_NOT_OWNER: String = "REPORTER_NOT_OWNER"
comptime CODE_BUFFER_FULL: String = "BUFFER_FULL"
comptime CODE_TOO_LARGE: String = "TOO_LARGE"
comptime CODE_DISCONNECTED: String = "DISCONNECTED"

# Exact cross-SDK error message for passing metadata on a call through an observer
comptime ERR_OBSERVER_CALL_NO_METADATA: String = (
    "a call through an observer takes no metadata; its target receives the"
    " observer's metadata"
)

# Default observe hook timeout (30 s)
comptime OBSERVER_ACK_TIMEOUT_MS: Int = 30_000


def default_worker_features() -> List[String]:
    """Features advertised by a native v2 Mojo worker on registration."""
    var features = List[String]()
    features.append(FEATURE_OBSERVE_V1)
    features.append(FEATURE_OBSERVE_V2)
    features.append(FEATURE_OBSERVE_CAPTURE)
    features.append(FEATURE_LOCAL_DISPATCH_V1)
    features.append(FEATURE_LARGE_MESSAGES_V1)
    return features^
