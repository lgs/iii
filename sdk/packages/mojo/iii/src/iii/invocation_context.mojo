# Copyright Motia LLC and/or licensed to Motia LLC under one or more
# contributor license agreements. Licensed under the Apache License 2.0.
# See LICENSE file for details.
"""Explicit invocation context passed to every Mojo handler and outbound call."""

from std.collections import Optional
from .internal.json import JsonValue
from .protocol import Caller
from .metadata import normalize_metadata


struct InvocationContext(Copyable, Movable):
    """Per-invocation context carried explicitly (no thread-local state)."""

    var invocation_id: Optional[String]
    var function_id: String
    var namespace: Optional[String]
    var caller: Optional[Caller]
    var traceparent: Optional[String]
    var baggage: Optional[String]
    var observe_depth: Int64
    var metadata: Optional[JsonValue]

    def __init__(
        out self,
        function_id: String = "",
        invocation_id: Optional[String] = None,
        namespace: Optional[String] = None,
        caller: Optional[Caller] = None,
        traceparent: Optional[String] = None,
        baggage: Optional[String] = None,
        observe_depth: Int64 = 0,
        metadata: Optional[JsonValue] = None,
    ):
        self.function_id = function_id
        self.invocation_id = invocation_id
        self.namespace = namespace
        self.caller = caller.copy()
        self.traceparent = traceparent
        self.baggage = baggage
        self.observe_depth = observe_depth
        self.metadata = normalize_metadata(metadata)
