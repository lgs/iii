# Copyright Motia LLC and/or licensed to Motia LLC under one or more
# contributor license agreements. Licensed under the Apache License 2.0.
# See LICENSE file for details.
"""Pure-Mojo SDK for the iii engine (Phase 1)."""

from .constants import (
    SDK_RUNTIME,
    SDK_VERSION,
    DEFAULT_ENGINE_ADDRESS,
    DEFAULT_NAMESPACE,
    MAX_WS_FRAME_BYTES,
    MAX_WS_MESSAGE_BYTES,
    FEATURE_OBSERVE_V1,
    FEATURE_OBSERVE_V2,
    FEATURE_OBSERVE_CAPTURE,
    FEATURE_LOCAL_DISPATCH_V1,
    FEATURE_LARGE_MESSAGES_V1,
    ERR_OBSERVER_CALL_NO_METADATA,
    default_worker_features,
)
from .errors import IIIError, ObserveRejection
from .protocol import (
    Capture,
    ObserverState,
    InvocationStatus,
    ErrorBody,
    CallAction,
    ParentCaller,
    Caller,
    Activation,
    ObserveSource,
    ObserveTarget,
    ObserverView,
    ObservedItem,
    LocalFunctionStats,
    DroppedReportStats,
    Message,
    decode_message,
    encode_message,
)
from .metadata import normalize_metadata
from .invocation_context import InvocationContext
from .lifecycle import ConnectionState, validate_namespace
from .worker_metadata import build_worker_register_payload
from .client import Client, ClientOptions, HandlerFn, RegisteredFunctionInfo
