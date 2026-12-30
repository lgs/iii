# Copyright Motia LLC and/or licensed to Motia LLC under one or more
# contributor license agreements. Licensed under the Apache License 2.0.
# See LICENSE file for details.
"""iii engine WebSocket wire protocol (observe v2 compatible).

Follows every rule in `sdk/fixtures/protocol/observe/README.md`:
- Tagged by lowercase `"type"`.
- Optional fields omitted when unset; decoders read `null` as absent.
- Distinct `null` vs absent preserved via `Optional[JsonValue]` for `result`,
  `input`, `output`, `error`, and `metadata`.
- Default values omitted on send for: `private: false`, `observable: true`,
  `delivered: false`, `output_is_input: false`, `observe_depth: 0`.
- `matched` preserves `[]` distinctly from absent.
- Unknown string enum values (`capture`, `state`, `status`) round-trip verbatim.
- Lenient decoding on additive fields (`caller`, `observe_depth`, `activation`,
  `matched`, `delivered`, `features`).
- No `observe` field on `RegisterFunctionMsg` (v2 SDKs never emit it).
"""

from std.collections import List, Optional
from .constants import DEFAULT_NAMESPACE
from .internal.json import JsonValue, parse_json, to_json


# ────────────────────────── Wire string enums ──────────────────────────


struct Capture(Copyable, Movable, Equatable):
    var wire: String

    def __init__(out self, wire: String):
        self.wire = wire

    @staticmethod
    def input() -> Capture:
        return Capture("input")

    @staticmethod
    def output() -> Capture:
        return Capture("output")

    @staticmethod
    def error() -> Capture:
        return Capture("error")

    @staticmethod
    def caller() -> Capture:
        return Capture("caller")

    @staticmethod
    def metadata() -> Capture:
        return Capture("metadata")

    def is_known(self) -> Bool:
        return (
            self.wire == "input"
            or self.wire == "output"
            or self.wire == "error"
            or self.wire == "caller"
            or self.wire == "metadata"
        )

    def __eq__(self, other: Self) -> Bool:
        return self.wire == other.wire


struct ObserverState(Copyable, Movable, Equatable):
    var wire: String

    def __init__(out self, wire: String):
        self.wire = wire

    @staticmethod
    def pending() -> ObserverState:
        return ObserverState("pending")

    @staticmethod
    def active() -> ObserverState:
        return ObserverState("active")

    @staticmethod
    def suspended() -> ObserverState:
        return ObserverState("suspended")

    @staticmethod
    def error() -> ObserverState:
        return ObserverState("error")

    @staticmethod
    def disposed() -> ObserverState:
        return ObserverState("disposed")

    def __eq__(self, other: Self) -> Bool:
        return self.wire == other.wire


struct InvocationStatus(Copyable, Movable, Equatable):
    var wire: String

    def __init__(out self, wire: String):
        self.wire = wire

    @staticmethod
    def success() -> InvocationStatus:
        return InvocationStatus("success")

    @staticmethod
    def error() -> InvocationStatus:
        return InvocationStatus("error")

    def __eq__(self, other: Self) -> Bool:
        return self.wire == other.wire


# ────────────────────────── Shared wire structs ──────────────────────────


struct ErrorBody(Copyable, Movable):
    var code: String
    var message: String
    var stacktrace: Optional[String]

    def __init__(
        out self,
        code: String,
        message: String,
        stacktrace: Optional[String] = None,
    ):
        self.code = code
        self.message = message
        self.stacktrace = stacktrace

    def to_json_value(self) raises -> JsonValue:
        var obj = JsonValue.object()
        obj.set("code", JsonValue.from_string(self.code))
        obj.set("message", JsonValue.from_string(self.message))
        if self.stacktrace:
            obj.set("stacktrace", JsonValue.from_string(self.stacktrace.value()))
        return obj^

    @staticmethod
    def from_json_value(v: JsonValue) raises -> ErrorBody:
        var code = v.get_string("code").or_else("")
        var message = v.get_string("message").or_else("")
        var stacktrace = v.get_string("stacktrace")
        return ErrorBody(code, message, stacktrace)


struct CallAction(Copyable, Movable):
    """`enqueue` (with queue name) or `void`."""

    var action_type: String
    var queue: Optional[String]

    def __init__(out self, action_type: String, queue: Optional[String] = None):
        self.action_type = action_type
        self.queue = queue

    @staticmethod
    def void() -> CallAction:
        return CallAction("void")

    @staticmethod
    def enqueue(queue: String) -> CallAction:
        return CallAction("enqueue", queue)

    def to_json_value(self) raises -> JsonValue:
        var obj = JsonValue.object()
        obj.set("type", JsonValue.from_string(self.action_type))
        if self.queue:
            obj.set("queue", JsonValue.from_string(self.queue.value()))
        return obj^

    @staticmethod
    def from_json_value(v: JsonValue) raises -> CallAction:
        var t = v.get_required_string("type")
        var q = v.get_string("queue")
        return CallAction(t, q)


struct ParentCaller(Copyable, Movable):
    var worker_id: Optional[String]
    var worker_name: Optional[String]
    var function_id: Optional[String]
    var invocation_id: Optional[String]

    def __init__(
        out self,
        worker_id: Optional[String] = None,
        worker_name: Optional[String] = None,
        function_id: Optional[String] = None,
        invocation_id: Optional[String] = None,
    ):
        self.worker_id = worker_id
        self.worker_name = worker_name
        self.function_id = function_id
        self.invocation_id = invocation_id

    def to_json_value(self) raises -> JsonValue:
        var obj = JsonValue.object()
        if self.worker_id:
            obj.set("worker_id", JsonValue.from_string(self.worker_id.value()))
        if self.worker_name:
            obj.set("worker_name", JsonValue.from_string(self.worker_name.value()))
        if self.function_id:
            obj.set("function_id", JsonValue.from_string(self.function_id.value()))
        if self.invocation_id:
            obj.set("invocation_id", JsonValue.from_string(self.invocation_id.value()))
        return obj^

    @staticmethod
    def from_json_value(v: JsonValue) raises -> ParentCaller:
        return ParentCaller(
            v.get_string("worker_id"),
            v.get_string("worker_name"),
            v.get_string("function_id"),
            v.get_string("invocation_id"),
        )


struct Caller(Copyable, Movable):
    var worker_id: Optional[String]
    var worker_name: Optional[String]
    var function_id: Optional[String]
    var invocation_id: Optional[String]
    var parent: Optional[ParentCaller]

    def __init__(
        out self,
        worker_id: Optional[String] = None,
        worker_name: Optional[String] = None,
        function_id: Optional[String] = None,
        invocation_id: Optional[String] = None,
        parent: Optional[ParentCaller] = None,
    ):
        self.worker_id = worker_id
        self.worker_name = worker_name
        self.function_id = function_id
        self.invocation_id = invocation_id
        self.parent = parent.copy()

    def to_json_value(self) raises -> JsonValue:
        var obj = JsonValue.object()
        if self.worker_id:
            obj.set("worker_id", JsonValue.from_string(self.worker_id.value()))
        if self.worker_name:
            obj.set("worker_name", JsonValue.from_string(self.worker_name.value()))
        if self.function_id:
            obj.set("function_id", JsonValue.from_string(self.function_id.value()))
        if self.invocation_id:
            obj.set("invocation_id", JsonValue.from_string(self.invocation_id.value()))
        if self.parent:
            obj.set("parent", self.parent.value().to_json_value())
        return obj^

    @staticmethod
    def from_json_value(v: JsonValue) raises -> Caller:
        var parent: Optional[ParentCaller] = None
        var pv = v.get("parent")
        if pv and pv.value().is_object():
            parent = ParentCaller.from_json_value(pv.value())
        return Caller(
            v.get_string("worker_id"),
            v.get_string("worker_name"),
            v.get_string("function_id"),
            v.get_string("invocation_id"),
            parent,
        )


struct Activation(Copyable, Movable):
    var observer_id: String
    var activation_id: Optional[String]

    def __init__(
        out self,
        observer_id: String,
        activation_id: Optional[String] = None,
    ):
        self.observer_id = observer_id
        self.activation_id = activation_id

    def to_json_value(self) raises -> JsonValue:
        var obj = JsonValue.object()
        obj.set("observer_id", JsonValue.from_string(self.observer_id))
        if self.activation_id:
            obj.set(
                "activation_id",
                JsonValue.from_string(self.activation_id.value()),
            )
        return obj^

    @staticmethod
    def from_json_value(v: JsonValue) raises -> Activation:
        var obs_id = v.get_required_string("observer_id")
        var act_id = v.get_string("activation_id")
        return Activation(obs_id, act_id)


struct ObserveSource(Copyable, Movable):
    var function_id: String
    var namespace: Optional[String]
    var args: Optional[JsonValue]
    var filters: Optional[JsonValue]
    var capture: Optional[List[Capture]]
    var on: Optional[JsonValue]
    var deliver: Optional[JsonValue]

    def __init__(
        out self,
        function_id: String,
        namespace: Optional[String] = None,
        args: Optional[JsonValue] = None,
        filters: Optional[JsonValue] = None,
        capture: Optional[List[Capture]] = None,
        on: Optional[JsonValue] = None,
        deliver: Optional[JsonValue] = None,
    ):
        self.function_id = function_id
        self.namespace = namespace
        self.args = args.copy()
        self.filters = filters.copy()
        self.capture = capture.copy()
        self.on = on.copy()
        self.deliver = deliver.copy()

    def to_json_value(self) raises -> JsonValue:
        var obj = JsonValue.object()
        obj.set("function_id", JsonValue.from_string(self.function_id))
        if self.namespace:
            obj.set("namespace", JsonValue.from_string(self.namespace.value()))
        if self.args:
            obj.set("args", self.args.value().copy())
        if self.filters:
            obj.set("filters", self.filters.value().copy())
        if self.capture:
            var arr = JsonValue.array()
            var caps = self.capture.value().copy()
            for i in range(len(caps)):
                arr.push(JsonValue.from_string(caps[i].wire))
            obj.set("capture", arr^)
        if self.on:
            obj.set("on", self.on.value().copy())
        if self.deliver:
            obj.set("deliver", self.deliver.value().copy())
        return obj^

    @staticmethod
    def from_json_value(v: JsonValue) raises -> ObserveSource:
        var fn_id = v.get_required_string("function_id")
        var ns = v.get_string("namespace")
        var args = _get_optional_non_null(v, "args")
        var filters = _get_optional_non_null(v, "filters")
        var capture: Optional[List[Capture]] = None
        var cv = v.get_string_list("capture")
        if cv:
            var raw_caps = cv.value().copy()
            var caps = List[Capture](capacity=len(raw_caps))
            for i in range(len(raw_caps)):
                caps.append(Capture(raw_caps[i]))
            capture = caps^
        var on_val = _get_optional_non_null(v, "on")
        var deliver_val = _get_optional_non_null(v, "deliver")
        return ObserveSource(fn_id, ns, args, filters, capture, on_val, deliver_val)


struct ObserveTarget(Copyable, Movable):
    var function_id: String
    var namespace: Optional[String]

    def __init__(out self, function_id: String, namespace: Optional[String] = None):
        self.function_id = function_id
        self.namespace = namespace

    def to_json_value(self) raises -> JsonValue:
        var obj = JsonValue.object()
        obj.set("function_id", JsonValue.from_string(self.function_id))
        if self.namespace:
            obj.set("namespace", JsonValue.from_string(self.namespace.value()))
        return obj^

    @staticmethod
    def from_json_value(v: JsonValue) raises -> ObserveTarget:
        return ObserveTarget(v.get_required_string("function_id"), v.get_string("namespace"))


struct ObserverView(Copyable, Movable):
    var id: String
    var args: JsonValue
    var filters: JsonValue
    var target: String
    var capture: List[Capture]
    var fires_on: List[String]
    var on: Optional[String]

    def __init__(
        out self,
        id: String,
        args: JsonValue,
        filters: JsonValue,
        target: String,
        var capture: List[Capture],
        var fires_on: List[String] = List[String](),
        on: Optional[String] = None,
    ):
        self.id = id
        self.args = args.copy()
        self.filters = filters.copy()
        self.target = target
        self.capture = capture^
        self.fires_on = fires_on^
        self.on = on

    def to_json_value(self) raises -> JsonValue:
        var obj = JsonValue.object()
        obj.set("id", JsonValue.from_string(self.id))
        obj.set("args", self.args.copy())
        obj.set("filters", self.filters.copy())
        obj.set("target", JsonValue.from_string(self.target))
        var caps = JsonValue.array()
        for i in range(len(self.capture)):
            caps.push(JsonValue.from_string(self.capture[i].wire))
        obj.set("capture", caps^)
        if len(self.fires_on) > 0:
            var fo = JsonValue.array()
            for i in range(len(self.fires_on)):
                fo.push(JsonValue.from_string(self.fires_on[i]))
            obj.set("fires_on", fo^)
        if self.on:
            obj.set("on", JsonValue.from_string(self.on.value()))
        return obj^

    @staticmethod
    def from_json_value(v: JsonValue) raises -> ObserverView:
        var id = v.get_required_string("id")
        var args = _get_optional_non_null(v, "args").or_else(JsonValue.object())
        var filters = _get_optional_non_null(v, "filters").or_else(JsonValue.object())
        var target = v.get_required_string("target")
        var caps = List[Capture]()
        var raw_caps = v.get_string_list("capture")
        if raw_caps:
            var rc = raw_caps.value().copy()
            for i in range(len(rc)):
                caps.append(Capture(rc[i]))
        var fires_on = v.get_string_list("fires_on").or_else(List[String]())
        var on_str = v.get_string("on")
        return ObserverView(id, args, filters, target, caps^, fires_on^, on_str)


struct ObservedItem(Copyable, Movable):
    """Item of `invocationsobserved`; preserves null vs absent on payload fields."""

    var function_id: String
    var namespace: Optional[String]
    var invocation_id: String
    var matched: List[String]
    var status: InvocationStatus
    var input: Optional[JsonValue]
    var output: Optional[JsonValue]
    var output_is_input: Bool
    var error: Optional[JsonValue]
    var caller: Optional[Caller]
    var metadata: Optional[JsonValue]
    var started_at_ms: Int64
    var duration_ms: Float64
    var observe_depth: Int64
    var traceparent: Optional[String]
    var baggage: Optional[String]

    def __init__(
        out self,
        function_id: String,
        invocation_id: String,
        var matched: List[String],
        status: InvocationStatus,
        started_at_ms: Int64,
        duration_ms: Float64,
        observe_depth: Int64 = 0,
        namespace: Optional[String] = None,
        input: Optional[JsonValue] = None,
        output: Optional[JsonValue] = None,
        output_is_input: Bool = False,
        error: Optional[JsonValue] = None,
        caller: Optional[Caller] = None,
        metadata: Optional[JsonValue] = None,
        traceparent: Optional[String] = None,
        baggage: Optional[String] = None,
    ):
        self.function_id = function_id
        self.namespace = namespace
        self.invocation_id = invocation_id
        self.matched = matched^
        self.status = status.copy()
        self.input = input.copy()
        self.output = output.copy()
        self.output_is_input = output_is_input
        self.error = error.copy()
        self.caller = caller.copy()
        self.metadata = metadata.copy()
        self.started_at_ms = started_at_ms
        self.duration_ms = duration_ms
        self.observe_depth = observe_depth
        self.traceparent = traceparent
        self.baggage = baggage

    def to_json_value(self) raises -> JsonValue:
        var obj = JsonValue.object()
        obj.set("function_id", JsonValue.from_string(self.function_id))
        if self.namespace:
            obj.set("namespace", JsonValue.from_string(self.namespace.value()))
        obj.set("invocation_id", JsonValue.from_string(self.invocation_id))
        obj.set("matched", _string_list_to_json(self.matched))
        obj.set("status", JsonValue.from_string(self.status.wire))
        if self.input:
            obj.set("input", self.input.value().copy())
        if self.output:
            obj.set("output", self.output.value().copy())
        if self.output_is_input:
            obj.set("output_is_input", JsonValue.from_bool(True))
        if self.error:
            obj.set("error", self.error.value().copy())
        if self.caller:
            obj.set("caller", self.caller.value().to_json_value())
        if self.metadata:
            obj.set("metadata", self.metadata.value().copy())
        obj.set("started_at_ms", JsonValue.from_int(self.started_at_ms))
        obj.set("duration_ms", JsonValue.from_float(self.duration_ms))
        obj.set("observe_depth", JsonValue.from_int(self.observe_depth))
        if self.traceparent:
            obj.set("traceparent", JsonValue.from_string(self.traceparent.value()))
        if self.baggage:
            obj.set("baggage", JsonValue.from_string(self.baggage.value()))
        return obj^

    @staticmethod
    def from_json_value(v: JsonValue) raises -> ObservedItem:
        var caller: Optional[Caller] = None
        var cv = v.get("caller")
        if cv and cv.value().is_object():
            caller = Caller.from_json_value(cv.value())
        return ObservedItem(
            function_id=v.get_required_string("function_id"),
            invocation_id=v.get_required_string("invocation_id"),
            matched=v.get_string_list("matched").or_else(List[String]()),
            status=InvocationStatus(v.get_required_string("status")),
            started_at_ms=v.get_int("started_at_ms").or_else(Int64(0)),
            duration_ms=v.get_float("duration_ms").or_else(0.0),
            observe_depth=v.get_int("observe_depth").or_else(Int64(0)),
            namespace=v.get_string("namespace"),
            input=v.get("input"),
            output=v.get("output"),
            output_is_input=v.get_bool("output_is_input").or_else(False),
            error=v.get("error"),
            caller=caller,
            metadata=v.get("metadata"),
            traceparent=v.get_string("traceparent"),
            baggage=v.get_string("baggage"),
        )


struct LocalFunctionStats(Copyable, Movable):
    var function_id: String
    var count: Int64
    var errors: Int64
    var duration_ms_sum: Float64

    def __init__(
        out self,
        function_id: String,
        count: Int64,
        errors: Int64 = 0,
        duration_ms_sum: Float64 = 0.0,
    ):
        self.function_id = function_id
        self.count = count
        self.errors = errors
        self.duration_ms_sum = duration_ms_sum

    def to_json_value(self) raises -> JsonValue:
        var obj = JsonValue.object()
        obj.set("function_id", JsonValue.from_string(self.function_id))
        obj.set("count", JsonValue.from_int(self.count))
        obj.set("errors", JsonValue.from_int(self.errors))
        obj.set("duration_ms_sum", JsonValue.from_float(self.duration_ms_sum))
        return obj^

    @staticmethod
    def from_json_value(v: JsonValue) raises -> LocalFunctionStats:
        return LocalFunctionStats(
            v.get_required_string("function_id"),
            v.get_int("count").or_else(Int64(0)),
            v.get_int("errors").or_else(Int64(0)),
            v.get_float("duration_ms_sum").or_else(0.0),
        )


struct DroppedReportStats(Copyable, Movable):
    var function_id: String
    var reason: String
    var count: Int64

    def __init__(out self, function_id: String, reason: String, count: Int64):
        self.function_id = function_id
        self.reason = reason
        self.count = count

    def to_json_value(self) raises -> JsonValue:
        var obj = JsonValue.object()
        obj.set("function_id", JsonValue.from_string(self.function_id))
        obj.set("reason", JsonValue.from_string(self.reason))
        obj.set("count", JsonValue.from_int(self.count))
        return obj^

    @staticmethod
    def from_json_value(v: JsonValue) raises -> DroppedReportStats:
        return DroppedReportStats(
            v.get_required_string("function_id"),
            v.get_required_string("reason"),
            v.get_int("count").or_else(Int64(0)),
        )


# ────────────────────────── Wire helpers ──────────────────────────


def _get_optional_non_null(v: JsonValue, key: String) -> Optional[JsonValue]:
    var found = v.get(key)
    if not found or found.value().is_null():
        return None
    return found^


def _string_list_to_json(items: List[String]) raises -> JsonValue:
    var arr = JsonValue.array()
    for i in range(len(items)):
        arr.push(JsonValue.from_string(items[i]))
    return arr^


def _decode_features_lenient(v: JsonValue) -> List[String]:
    var out = List[String]()
    var f = v.get("features")
    if not f or not f.value().is_array():
        return out^
    var arr = f.value().copy()
    for i in range(len(arr._array)):
        if arr._array[i].is_string():
            try:
                out.append(arr._array[i].as_string())
            except:
                pass
    return out^


def _decode_matched_lenient(v: JsonValue) -> Optional[List[String]]:
    var idx = v.get_index("matched")
    if idx < 0:
        return None
    var mv = v._values[idx].copy()
    if mv.is_null():
        return None
    if not mv.is_array():
        return List[String]()
    var out = List[String]()
    for i in range(len(mv._array)):
        if mv._array[i].is_string():
            try:
                out.append(mv._array[i].as_string())
            except:
                pass
    return out^


def _decode_only_true(v: JsonValue, key: String) -> Bool:
    var found = v.get(key)
    if not found or not found.value().is_bool():
        return False
    try:
        return found.value().as_bool()
    except:
        return False


def _decode_caller_lenient(v: JsonValue) -> Optional[Caller]:
    var found = v.get("caller")
    if not found or not found.value().is_object():
        return None
    try:
        return Caller.from_json_value(found.value())
    except:
        return None


def _decode_activation_lenient(v: JsonValue) -> Optional[Activation]:
    var found = v.get("activation")
    if not found or not found.value().is_object():
        return None
    try:
        return Activation.from_json_value(found.value())
    except:
        return None


def _decode_depth_lenient(v: JsonValue) -> Int64:
    var found = v.get("observe_depth")
    if not found or not found.value().is_int():
        return Int64(0)
    try:
        return found.value().as_int()
    except:
        return Int64(0)


# ────────────────────────── Wire message struct ──────────────────────────


struct Message(Copyable, Movable):
    """Decoded iii protocol frame; round-trips through `decode_message`/`encode_message`."""

    var msg_type: String
    # Common / function / invocation fields
    var id: Optional[String]
    var function_id: Optional[String]
    var invocation_id: Optional[String]
    var namespace: Optional[String]
    var description: Optional[String]
    var request_format: Optional[JsonValue]
    var response_format: Optional[JsonValue]
    var args_format: Optional[JsonValue]
    var metadata: Optional[JsonValue]
    var invocation: Optional[JsonValue]
    var private: Bool
    var observable: Bool
    var data: Optional[JsonValue]
    var result: Optional[JsonValue]
    var error: Optional[ErrorBody]
    var traceparent: Optional[String]
    var baggage: Optional[String]
    var action: Optional[CallAction]
    var caller: Optional[Caller]
    var observe_depth: Int64
    var activation: Optional[Activation]
    var matched: Optional[List[String]]
    var delivered: Bool
    # Service / worker registration fields
    var name: Optional[String]
    var parent_service_id: Optional[String]
    var worker_id: Optional[String]
    var previous_worker_id: Optional[String]
    var reattach_token: Optional[String]
    var features: List[String]
    var code: Optional[String]
    var worker_name: Optional[String]
    var owner_worker_id: Optional[String]
    # Observe fields
    var source: Optional[ObserveSource]
    var target: Optional[ObserveTarget]
    var max_fires: Optional[Int64]
    var expires_in_ms: Optional[Int64]
    var max_in_flight: Optional[Int64]
    var state: Optional[ObserverState]
    var warnings: List[String]
    var reason: Optional[ErrorBody]
    var fires: Int64
    var revision: Int64
    var local_dispatch: Bool
    var observers: List[ObserverView]
    var observer: Optional[ObserverView]
    var items: List[ObservedItem]
    var window_ms: Int64
    var functions: List[LocalFunctionStats]
    var dropped_reports: List[DroppedReportStats]

    def __init__(out self, msg_type: String):
        self.msg_type = msg_type
        self.id = None
        self.function_id = None
        self.invocation_id = None
        self.namespace = None
        self.description = None
        self.request_format = None
        self.response_format = None
        self.args_format = None
        self.metadata = None
        self.invocation = None
        self.private = False
        self.observable = True
        self.data = None
        self.result = None
        self.error = None
        self.traceparent = None
        self.baggage = None
        self.action = None
        self.caller = None
        self.observe_depth = 0
        self.activation = None
        self.matched = None
        self.delivered = False
        self.name = None
        self.parent_service_id = None
        self.worker_id = None
        self.previous_worker_id = None
        self.reattach_token = None
        self.features = List[String]()
        self.code = None
        self.worker_name = None
        self.owner_worker_id = None
        self.source = None
        self.target = None
        self.max_fires = None
        self.expires_in_ms = None
        self.max_in_flight = None
        self.state = None
        self.warnings = List[String]()
        self.reason = None
        self.fires = 0
        self.revision = 0
        self.local_dispatch = False
        self.observers = List[ObserverView]()
        self.observer = None
        self.items = List[ObservedItem]()
        self.window_ms = 0
        self.functions = List[LocalFunctionStats]()
        self.dropped_reports = List[DroppedReportStats]()

    def to_json_value(self) raises -> JsonValue:
        var obj = JsonValue.object()
        obj.set("type", JsonValue.from_string(self.msg_type))

        if self.msg_type == "registerfunction":
            obj.set("id", JsonValue.from_string(self.id.value()))
            if self.description:
                obj.set("description", JsonValue.from_string(self.description.value()))
            if self.request_format:
                obj.set("request_format", self.request_format.value().copy())
            if self.response_format:
                obj.set("response_format", self.response_format.value().copy())
            if self.metadata:
                obj.set("metadata", self.metadata.value().copy())
            if self.invocation:
                obj.set("invocation", self.invocation.value().copy())
            if self.args_format:
                obj.set("args_format", self.args_format.value().copy())
            if self.private:
                obj.set("private", JsonValue.from_bool(True))
            if not self.observable:
                obj.set("observable", JsonValue.from_bool(False))
            # NEVER emit "observe" on registerfunction (v2 contract).

        elif self.msg_type == "unregisterfunction":
            obj.set("id", JsonValue.from_string(self.id.value()))

        elif self.msg_type == "invokefunction":
            if self.invocation_id:
                obj.set("invocation_id", JsonValue.from_string(self.invocation_id.value()))
            obj.set("function_id", JsonValue.from_string(self.function_id.value()))
            if self.data:
                obj.set("data", self.data.value().copy())
            else:
                obj.set("data", JsonValue.null())
            if self.traceparent:
                obj.set("traceparent", JsonValue.from_string(self.traceparent.value()))
            if self.baggage:
                obj.set("baggage", JsonValue.from_string(self.baggage.value()))
            if self.action:
                obj.set("action", self.action.value().to_json_value())
            if self.metadata:
                obj.set("metadata", self.metadata.value().copy())
            if self.namespace:
                obj.set("namespace", JsonValue.from_string(self.namespace.value()))
            if self.caller:
                obj.set("caller", self.caller.value().to_json_value())
            if self.observe_depth != 0:
                obj.set("observe_depth", JsonValue.from_int(self.observe_depth))
            if self.activation:
                obj.set("activation", self.activation.value().to_json_value())

        elif self.msg_type == "invocationresult":
            obj.set("invocation_id", JsonValue.from_string(self.invocation_id.value()))
            obj.set("function_id", JsonValue.from_string(self.function_id.value()))
            if self.result:
                obj.set("result", self.result.value().copy())
            if self.error:
                obj.set("error", self.error.value().to_json_value())
            if self.traceparent:
                obj.set("traceparent", JsonValue.from_string(self.traceparent.value()))
            if self.baggage:
                obj.set("baggage", JsonValue.from_string(self.baggage.value()))
            if self.matched:
                obj.set("matched", _string_list_to_json(self.matched.value()))
            if self.delivered:
                obj.set("delivered", JsonValue.from_bool(True))

        elif self.msg_type == "registerservice":
            obj.set("id", JsonValue.from_string(self.id.value()))
            obj.set("name", JsonValue.from_string(self.name.or_else("")))
            if self.description:
                obj.set("description", JsonValue.from_string(self.description.value()))
            if self.parent_service_id:
                obj.set(
                    "parent_service_id",
                    JsonValue.from_string(self.parent_service_id.value()),
                )

        elif self.msg_type == "ping" or self.msg_type == "pong":
            pass

        elif self.msg_type == "reattach":
            obj.set(
                "previous_worker_id",
                JsonValue.from_string(self.previous_worker_id.value()),
            )
            if self.reattach_token:
                obj.set(
                    "reattach_token",
                    JsonValue.from_string(self.reattach_token.value()),
                )

        elif self.msg_type == "workerregistered":
            obj.set("worker_id", JsonValue.from_string(self.worker_id.value()))
            if self.reattach_token:
                obj.set(
                    "reattach_token",
                    JsonValue.from_string(self.reattach_token.value()),
                )
            if len(self.features) > 0:
                obj.set("features", _string_list_to_json(self.features))

        elif self.msg_type == "registrationrejected":
            obj.set("code", JsonValue.from_string(self.code.value()))
            obj.set("namespace", JsonValue.from_string(self.namespace.value()))
            if self.worker_name:
                obj.set("worker_name", JsonValue.from_string(self.worker_name.value()))
            if self.function_id:
                obj.set("function_id", JsonValue.from_string(self.function_id.value()))
            obj.set(
                "owner_worker_id",
                JsonValue.from_string(self.owner_worker_id.or_else("")),
            )

        elif self.msg_type == "observe":
            obj.set("id", JsonValue.from_string(self.id.value()))
            obj.set("source", self.source.value().to_json_value())
            obj.set("target", self.target.value().to_json_value())
            if self.metadata:
                obj.set("metadata", self.metadata.value().copy())
            if self.max_fires:
                obj.set("max_fires", JsonValue.from_int(self.max_fires.value()))
            if self.expires_in_ms:
                obj.set("expires_in_ms", JsonValue.from_int(self.expires_in_ms.value()))
            if self.max_in_flight:
                obj.set("max_in_flight", JsonValue.from_int(self.max_in_flight.value()))

        elif self.msg_type == "unobserve":
            obj.set("id", JsonValue.from_string(self.id.value()))

        elif self.msg_type == "observeresult":
            obj.set("id", JsonValue.from_string(self.id.value()))
            obj.set("state", JsonValue.from_string(self.state.value().wire))
            if self.error:
                obj.set("error", self.error.value().to_json_value())
            if len(self.warnings) > 0:
                obj.set("warnings", _string_list_to_json(self.warnings))

        elif self.msg_type == "observerstatechanged":
            obj.set("id", JsonValue.from_string(self.id.value()))
            obj.set("state", JsonValue.from_string(self.state.value().wire))
            if self.reason:
                obj.set("reason", self.reason.value().to_json_value())
            obj.set("fires", JsonValue.from_int(self.fires))

        elif self.msg_type == "functionregistered":
            obj.set("id", JsonValue.from_string(self.id.value()))
            obj.set(
                "namespace",
                JsonValue.from_string(self.namespace.or_else(DEFAULT_NAMESPACE)),
            )
            obj.set("revision", JsonValue.from_int(self.revision))
            obj.set("local_dispatch", JsonValue.from_bool(self.local_dispatch))
            var obs_arr = JsonValue.array()
            for i in range(len(self.observers)):
                obs_arr.push(self.observers[i].to_json_value())
            obj.set("observers", obs_arr^)

        elif self.msg_type == "observeradded":
            obj.set("function_id", JsonValue.from_string(self.function_id.value()))
            obj.set(
                "namespace",
                JsonValue.from_string(self.namespace.or_else(DEFAULT_NAMESPACE)),
            )
            obj.set("revision", JsonValue.from_int(self.revision))
            obj.set("observer", self.observer.value().to_json_value())

        elif self.msg_type == "observerremoved":
            obj.set("function_id", JsonValue.from_string(self.function_id.value()))
            obj.set(
                "namespace",
                JsonValue.from_string(self.namespace.or_else(DEFAULT_NAMESPACE)),
            )
            obj.set("revision", JsonValue.from_int(self.revision))
            obj.set("id", JsonValue.from_string(self.id.value()))

        elif self.msg_type == "observerack":
            obj.set("function_id", JsonValue.from_string(self.function_id.value()))
            if self.namespace:
                obj.set("namespace", JsonValue.from_string(self.namespace.value()))
            obj.set("id", JsonValue.from_string(self.id.value()))
            obj.set("revision", JsonValue.from_int(self.revision))
            if self.error:
                obj.set("error", self.error.value().to_json_value())

        elif self.msg_type == "invocationsobserved":
            var arr = JsonValue.array()
            for i in range(len(self.items)):
                arr.push(self.items[i].to_json_value())
            obj.set("items", arr^)

        elif self.msg_type == "localinvocationstats":
            obj.set("window_ms", JsonValue.from_int(self.window_ms))
            var fn_arr = JsonValue.array()
            for i in range(len(self.functions)):
                fn_arr.push(self.functions[i].to_json_value())
            obj.set("functions", fn_arr^)
            var dr_arr = JsonValue.array()
            for i in range(len(self.dropped_reports)):
                dr_arr.push(self.dropped_reports[i].to_json_value())
            obj.set("dropped_reports", dr_arr^)

        else:
            raise Error("unknown iii message type: " + self.msg_type)

        return obj^


def decode_message(raw_json: String) raises -> Message:
    """Decodes a wire JSON string into a `Message`."""
    var v = parse_json(raw_json)
    if not v.is_object():
        raise Error("iii protocol message must be a JSON object")
    var t = v.get_required_string("type")
    var m = Message(t)

    if t == "registerfunction":
        m.id = v.get_required_string("id")
        m.description = v.get_string("description")
        m.request_format = _get_optional_non_null(v, "request_format")
        m.response_format = _get_optional_non_null(v, "response_format")
        m.metadata = _get_optional_non_null(v, "metadata")
        m.invocation = _get_optional_non_null(v, "invocation")
        m.args_format = _get_optional_non_null(v, "args_format")
        m.private = v.get_bool("private").or_else(False)
        m.observable = v.get_bool("observable").or_else(True)

    elif t == "unregisterfunction":
        m.id = v.get_required_string("id")

    elif t == "invokefunction":
        m.invocation_id = v.get_string("invocation_id")
        m.function_id = v.get_required_string("function_id")
        m.data = v.get("data")
        m.traceparent = v.get_string("traceparent")
        m.baggage = v.get_string("baggage")
        var av = _get_optional_non_null(v, "action")
        if av and av.value().is_object():
            m.action = CallAction.from_json_value(av.value())
        m.metadata = _get_optional_non_null(v, "metadata")
        m.namespace = v.get_string("namespace")
        m.caller = _decode_caller_lenient(v)
        m.observe_depth = _decode_depth_lenient(v)
        m.activation = _decode_activation_lenient(v)

    elif t == "invocationresult":
        m.invocation_id = v.get_required_string("invocation_id")
        m.function_id = v.get_required_string("function_id")
        # Preserve explicit `"result": null` vs absent `result`.
        m.result = v.get("result")
        var ev = _get_optional_non_null(v, "error")
        if ev and ev.value().is_object():
            m.error = ErrorBody.from_json_value(ev.value())
        m.traceparent = v.get_string("traceparent")
        m.baggage = v.get_string("baggage")
        m.matched = _decode_matched_lenient(v)
        m.delivered = _decode_only_true(v, "delivered")

    elif t == "registerservice":
        m.id = v.get_required_string("id")
        m.name = v.get_string("name").or_else("")
        m.description = v.get_string("description")
        m.parent_service_id = v.get_string("parent_service_id")

    elif t == "ping" or t == "pong":
        pass

    elif t == "reattach":
        m.previous_worker_id = v.get_required_string("previous_worker_id")
        m.reattach_token = v.get_string("reattach_token")

    elif t == "workerregistered":
        m.worker_id = v.get_required_string("worker_id")
        m.reattach_token = v.get_string("reattach_token")
        m.features = _decode_features_lenient(v)

    elif t == "registrationrejected":
        m.code = v.get_required_string("code")
        m.namespace = v.get_required_string("namespace")
        m.worker_name = v.get_string("worker_name")
        m.function_id = v.get_string("function_id")
        m.owner_worker_id = v.get_string("owner_worker_id").or_else("")

    elif t == "observe":
        m.id = v.get_required_string("id")
        var sv = v.get("source")
        if not sv or not sv.value().is_object():
            raise Error("observe message missing object field: source")
        m.source = ObserveSource.from_json_value(sv.value())
        var tv = v.get("target")
        if not tv or not tv.value().is_object():
            raise Error("observe message missing object field: target")
        m.target = ObserveTarget.from_json_value(tv.value())
        m.metadata = _get_optional_non_null(v, "metadata")
        m.max_fires = v.get_int("max_fires")
        m.expires_in_ms = v.get_int("expires_in_ms")
        m.max_in_flight = v.get_int("max_in_flight")

    elif t == "unobserve":
        m.id = v.get_required_string("id")

    elif t == "observeresult":
        m.id = v.get_required_string("id")
        m.state = ObserverState(v.get_required_string("state"))
        var ev = _get_optional_non_null(v, "error")
        if ev and ev.value().is_object():
            m.error = ErrorBody.from_json_value(ev.value())
        m.warnings = v.get_string_list("warnings").or_else(List[String]())

    elif t == "observerstatechanged":
        m.id = v.get_required_string("id")
        m.state = ObserverState(v.get_required_string("state"))
        var rv = _get_optional_non_null(v, "reason")
        if rv and rv.value().is_object():
            m.reason = ErrorBody.from_json_value(rv.value())
        m.fires = v.get_int("fires").or_else(Int64(0))

    elif t == "functionregistered":
        m.id = v.get_required_string("id")
        m.namespace = v.get_string("namespace").or_else(DEFAULT_NAMESPACE)
        m.revision = v.get_int("revision").or_else(Int64(0))
        m.local_dispatch = v.get_bool("local_dispatch").or_else(False)
        var ov = v.get("observers")
        if ov and ov.value().is_array():
            var arr = ov.value().copy()
            for i in range(len(arr._array)):
                m.observers.append(ObserverView.from_json_value(arr._array[i]))

    elif t == "observeradded":
        m.function_id = v.get_required_string("function_id")
        m.namespace = v.get_string("namespace").or_else(DEFAULT_NAMESPACE)
        m.revision = v.get_int("revision").or_else(Int64(0))
        var ov = v.get("observer")
        if not ov or not ov.value().is_object():
            raise Error("observeradded missing object field: observer")
        m.observer = ObserverView.from_json_value(ov.value())

    elif t == "observerremoved":
        m.function_id = v.get_required_string("function_id")
        m.namespace = v.get_string("namespace").or_else(DEFAULT_NAMESPACE)
        m.revision = v.get_int("revision").or_else(Int64(0))
        m.id = v.get_required_string("id")

    elif t == "observerack":
        m.function_id = v.get_required_string("function_id")
        m.namespace = v.get_string("namespace")
        m.id = v.get_required_string("id")
        m.revision = v.get_int("revision").or_else(Int64(0))
        var ev = _get_optional_non_null(v, "error")
        if ev and ev.value().is_object():
            m.error = ErrorBody.from_json_value(ev.value())

    elif t == "invocationsobserved":
        var iv = v.get("items")
        if iv and iv.value().is_array():
            var arr = iv.value().copy()
            for i in range(len(arr._array)):
                m.items.append(ObservedItem.from_json_value(arr._array[i]))

    elif t == "localinvocationstats":
        m.window_ms = v.get_int("window_ms").or_else(Int64(0))
        var fv = v.get("functions")
        if fv and fv.value().is_array():
            var arr = fv.value().copy()
            for i in range(len(arr._array)):
                m.functions.append(LocalFunctionStats.from_json_value(arr._array[i]))
        var dv = v.get("dropped_reports")
        if dv and dv.value().is_array():
            var arr = dv.value().copy()
            for i in range(len(arr._array)):
                m.dropped_reports.append(
                    DroppedReportStats.from_json_value(arr._array[i])
                )

    else:
        raise Error("unknown iii message type: " + t)

    return m^


def encode_message(msg: Message) raises -> String:
    """Encodes a `Message` to compact wire JSON."""
    return to_json(msg.to_json_value())
