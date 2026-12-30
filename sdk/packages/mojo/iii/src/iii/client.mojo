# Copyright Motia LLC and/or licensed to Motia LLC under one or more
# contributor license agreements. Licensed under the Apache License 2.0.
# See LICENSE file for details.
"""Phase 1 pure-Mojo iii worker client (ws://)."""

from std.collections import List, Dict, Optional
from .constants import (
    DEFAULT_ENGINE_ADDRESS,
    FN_WORKERS_REGISTER,
    FEATURE_OBSERVE_V2,
    CODE_NAMESPACE_FORBIDDEN,
)
from .errors import IIIError
from .lifecycle import ConnectionState, validate_namespace
from .invocation_context import InvocationContext
from .metadata import normalize_metadata
from .worker_metadata import build_worker_register_payload
from .protocol import (
    Message,
    CallAction,
    ErrorBody,
    Caller,
    decode_message,
    encode_message,
)
from .internal.json import JsonValue
from .internal.uuid import uuid_v4
from .internal.ws import WsConn


comptime HandlerFn = def(InvocationContext, JsonValue) raises thin -> Optional[JsonValue]


struct RegisteredFunctionInfo(Copyable, Movable):
    var id: String
    var description: Optional[String]
    var request_format: Optional[JsonValue]
    var response_format: Optional[JsonValue]
    var args_format: Optional[JsonValue]
    var metadata: Optional[JsonValue]
    var private: Bool
    var observable: Bool
    var local_dispatch: Bool
    var revision: Int64
    var handler: HandlerFn

    def __init__(
        out self,
        id: String,
        handler: HandlerFn,
        description: Optional[String] = None,
        request_format: Optional[JsonValue] = None,
        response_format: Optional[JsonValue] = None,
        args_format: Optional[JsonValue] = None,
        metadata: Optional[JsonValue] = None,
        private: Bool = False,
        observable: Bool = True,
    ):
        self.id = id
        self.handler = handler
        self.description = description
        self.request_format = request_format.copy()
        self.response_format = response_format.copy()
        self.args_format = args_format.copy()
        self.metadata = metadata.copy()
        self.private = private
        self.observable = observable
        self.local_dispatch = False
        self.revision = 0


struct ClientOptions(Copyable, Movable):
    var worker_name: String
    var namespace: Optional[String]
    var extra_headers: Dict[String, String]

    def __init__(
        out self,
        worker_name: String = "mojo-worker",
        namespace: Optional[String] = None,
        var extra_headers: Dict[String, String] = Dict[String, String](),
    ):
        self.worker_name = worker_name
        self.namespace = namespace
        self.extra_headers = extra_headers^


struct Client(Movable):
    """Pure-Mojo WebSocket worker client for the iii engine.

    Phase 1 supports:
    - `connect()` with `engine::workers::register` + `WorkerRegistered` handshake
    - `register_function()` with `FunctionRegistered` ack tracking
    - `call()`, `call_void()`, `call_enqueue()`
    - `serve_one()` / `serve_n()` for handling incoming routed invocations
    - `send_ws_ping()` and automatic Pong replies to server Ping frames
    - `reconnect()` with `Reattach` + `reattach_token` and registration replay
    """

    var address: String
    var options: ClientOptions
    var state: ConnectionState
    var worker_id: Optional[String]
    var reattach_token: Optional[String]
    var engine_features: List[String]
    var _conn: Optional[WsConn]
    var _functions: List[RegisteredFunctionInfo]

    def __init__(
        out self,
        address: String = DEFAULT_ENGINE_ADDRESS,
        var options: ClientOptions = ClientOptions(),
    ) raises:
        validate_namespace(options.namespace)
        self.address = address
        self.options = options^
        self.state = .disconnected
        self.worker_id = None
        self.reattach_token = None
        self.engine_features = List[String]()
        self._conn = None
        self._functions = List[RegisteredFunctionInfo]()

    def has_engine_feature(self, feature: String) -> Bool:
        for i in range(len(self.engine_features)):
            if self.engine_features[i] == feature:
                return True
        return False

    def supports_observe_v2(self) -> Bool:
        return self.has_engine_feature(FEATURE_OBSERVE_V2)

    def _send_message(mut self, msg: Message) raises:
        if not self._conn:
            raise Error("client is not connected")
        var wire = encode_message(msg)
        self._conn.value().send_text(wire)

    def _recv_message(mut self) raises -> Optional[Message]:
        if not self._conn:
            raise Error("client is not connected")
        var frame = self._conn.value().recv()
        if not frame:
            return None
        return decode_message(frame.value().as_text())

    def _send_worker_register(mut self) raises:
        var reg = Message("invokefunction")
        reg.function_id = FN_WORKERS_REGISTER
        reg.data = build_worker_register_payload(
            self.options.worker_name,
            self.options.namespace,
        )
        reg.action = CallAction.void()
        self._send_message(reg)

    def _await_worker_registered(mut self) raises:
        while True:
            var opt = self._recv_message()
            if not opt:
                self.state = .disconnected
                raise Error("connection closed before WorkerRegistered")
            var msg = opt.value().copy()
            if msg.msg_type == "workerregistered":
                self.worker_id = msg.worker_id
                self.reattach_token = msg.reattach_token
                self.engine_features = msg.features.copy()
                self.state = .connected
                return
            if msg.msg_type == "registrationrejected":
                var code = msg.code.or_else("UNKNOWN")
                if code == CODE_NAMESPACE_FORBIDDEN:
                    self.state = .closed
                raise Error(
                    "RegistrationRejected ("
                    + code
                    + ") in namespace '"
                    + msg.namespace.or_else("")
                    + "'"
                )
            if msg.msg_type == "ping":
                self._send_message(Message("pong"))

    def connect(mut self) raises:
        """Connects to the engine and completes the worker registration handshake."""
        self.state = .connecting
        var conn = WsConn.connect(self.address, self.options.extra_headers)
        self._conn = conn^
        self._send_worker_register()
        self._await_worker_registered()

    def _find_function_index(self, id: String) -> Int:
        for i in range(len(self._functions)):
            if self._functions[i].id == id:
                return i
        return -1

    def _send_register_function(mut self, info: RegisteredFunctionInfo) raises:
        var msg = Message("registerfunction")
        msg.id = info.id
        msg.description = info.description
        msg.request_format = info.request_format.copy()
        msg.response_format = info.response_format.copy()
        msg.args_format = info.args_format.copy()
        msg.metadata = info.metadata.copy()
        msg.private = info.private
        msg.observable = info.observable
        self._send_message(msg)

    def _await_function_registered(mut self, fn_id: String) raises:
        while True:
            var opt = self._recv_message()
            if not opt:
                self.state = .disconnected
                raise Error("connection closed waiting for FunctionRegistered: " + fn_id)
            var msg = opt.value().copy()
            if msg.msg_type == "functionregistered" and msg.id.or_else("") == fn_id:
                var idx = self._find_function_index(fn_id)
                if idx >= 0:
                    self._functions[idx].local_dispatch = msg.local_dispatch
                    self._functions[idx].revision = msg.revision
                return
            if msg.msg_type == "registrationrejected" and msg.function_id.or_else("") == fn_id:
                raise Error(
                    "RegistrationRejected ("
                    + msg.code.or_else("UNKNOWN")
                    + ") for function "
                    + fn_id
                )
            if msg.msg_type == "ping":
                self._send_message(Message("pong"))
            elif msg.msg_type == "invokefunction":
                self._handle_incoming_invocation(msg)

    def register_function(
        mut self,
        id: String,
        handler: HandlerFn,
        description: Optional[String] = None,
        request_format: Optional[JsonValue] = None,
        response_format: Optional[JsonValue] = None,
        args_format: Optional[JsonValue] = None,
        metadata: Optional[JsonValue] = None,
        private: Bool = False,
        observable: Bool = True,
    ) raises:
        """Registers a function with the engine and waits for confirmation."""
        var info = RegisteredFunctionInfo(
            id=id,
            handler=handler,
            description=description,
            request_format=request_format,
            response_format=response_format,
            args_format=args_format,
            metadata=metadata,
            private=private,
            observable=observable,
        )
        var idx = self._find_function_index(id)
        if idx >= 0:
            self._functions[idx] = info^
        else:
            self._functions.append(info^)

        if self.state == .connected:
            var send_idx = self._find_function_index(id)
            var info_copy = self._functions[send_idx].copy()
            self._send_register_function(info_copy)
            if self.supports_observe_v2():
                self._await_function_registered(id)

    def _handle_incoming_invocation(mut self, msg: Message) raises:
        var fn_id = msg.function_id.or_else("")
        var inv_id = msg.invocation_id
        var idx = self._find_function_index(fn_id)

        var reply = Message("invocationresult")
        reply.function_id = fn_id
        reply.traceparent = msg.traceparent
        reply.baggage = msg.baggage

        if idx < 0:
            if inv_id:
                reply.invocation_id = inv_id
                reply.error = ErrorBody("FUNCTION_NOT_FOUND", "No handler registered for " + fn_id)
                self._send_message(reply)
            return

        var ctx = InvocationContext(
            function_id=fn_id,
            invocation_id=inv_id,
            namespace=msg.namespace,
            caller=msg.caller,
            traceparent=msg.traceparent,
            baggage=msg.baggage,
            observe_depth=msg.observe_depth,
            metadata=msg.metadata,
        )
        var input_val = msg.data.copy().or_else(JsonValue.null())
        var handler = self._functions[idx].handler

        try:
            var out = handler(ctx, input_val)
            if inv_id:
                reply.invocation_id = inv_id
                reply.result = out.copy()
                self._send_message(reply)
        except e:
            if inv_id:
                reply.invocation_id = inv_id
                reply.error = ErrorBody("HANDLER_ERROR", String(e))
                self._send_message(reply)

    def serve_one(mut self) raises -> Bool:
        """Processes one incoming frame from the engine. Returns False on close."""
        var opt = self._recv_message()
        if not opt:
            self.state = .disconnected
            return False
        var msg = opt.value().copy()
        if msg.msg_type == "ping":
            self._send_message(Message("pong"))
        elif msg.msg_type == "invokefunction":
            self._handle_incoming_invocation(msg)
        return True

    def serve_n(mut self, count: Int) raises:
        """Serves `count` incoming frames (useful for deterministic tests)."""
        for _ in range(count):
            if not self.serve_one():
                return

    def send_ws_ping(mut self) raises:
        """Sends a WebSocket Ping control frame."""
        if not self._conn:
            raise Error("client is not connected")
        self._conn.value().send_ping()

    def send_protocol_ping(mut self) raises:
        """Sends a JSON `{"type":"ping"}` protocol frame."""
        self._send_message(Message("ping"))

    def call(
        mut self,
        function_id: String,
        payload: JsonValue,
        metadata: Optional[JsonValue] = None,
        namespace: Optional[String] = None,
        traceparent: Optional[String] = None,
        baggage: Optional[String] = None,
    ) raises -> Optional[JsonValue]:
        """Invokes a function and waits for its `InvocationResult`.

        Returns `None` when the remote function returned nothing (absent `result`),
        `Some(JsonValue.null())` when it explicitly returned `null`, or raises on
        remote error.
        """
        var inv_id = uuid_v4()
        var req = Message("invokefunction")
        req.invocation_id = inv_id
        req.function_id = function_id
        req.data = payload.copy()
        req.metadata = normalize_metadata(metadata)
        req.namespace = namespace
        req.traceparent = traceparent
        req.baggage = baggage
        self._send_message(req)

        while True:
            var opt = self._recv_message()
            if not opt:
                self.state = .disconnected
                raise Error("connection closed waiting for result of " + function_id)
            var msg = opt.value().copy()
            if msg.msg_type == "invocationresult" and msg.invocation_id.or_else("") == inv_id:
                if msg.error:
                    var eb = msg.error.value().copy()
                    raise Error(IIIError(eb.code, eb.message, eb.stacktrace).__str__())
                return msg.result.copy()
            if msg.msg_type == "ping":
                self._send_message(Message("pong"))
            elif msg.msg_type == "invokefunction":
                self._handle_incoming_invocation(msg)

    def call_void(
        mut self,
        function_id: String,
        payload: JsonValue,
        metadata: Optional[JsonValue] = None,
        namespace: Optional[String] = None,
    ) raises:
        """Fire-and-forget invocation (`action: { type: "void" }`)."""
        var req = Message("invokefunction")
        req.function_id = function_id
        req.data = payload.copy()
        req.action = CallAction.void()
        req.metadata = normalize_metadata(metadata)
        req.namespace = namespace
        self._send_message(req)

    def call_enqueue(
        mut self,
        function_id: String,
        queue: String,
        payload: JsonValue,
        metadata: Optional[JsonValue] = None,
        namespace: Optional[String] = None,
    ) raises:
        """Queued invocation (`action: { type: "enqueue", queue }`)."""
        var req = Message("invokefunction")
        req.function_id = function_id
        req.data = payload.copy()
        req.action = CallAction.enqueue(queue)
        req.metadata = normalize_metadata(metadata)
        req.namespace = namespace
        self._send_message(req)

    def reconnect(mut self) raises:
        """Reconnects to the engine, sends `Reattach` first, and replays registrations."""
        var prev_id = self.worker_id
        var prev_token = self.reattach_token

        if self._conn:
            var old = self._conn.take()
            try:
                old^.close()
            except:
                pass

        self.state = .reconnecting
        var conn = WsConn.connect(self.address, self.options.extra_headers)
        self._conn = conn^

        # Send Reattach before registration replay (engine/src/protocol.rs)
        if prev_id:
            var reattach = Message("reattach")
            reattach.previous_worker_id = prev_id
            reattach.reattach_token = prev_token
            self._send_message(reattach)

        self._send_worker_register()
        self._await_worker_registered()

        for i in range(len(self._functions)):
            var fn_id = self._functions[i].id
            var info_copy = self._functions[i].copy()
            self._send_register_function(info_copy)
            if self.supports_observe_v2():
                self._await_function_registered(fn_id)

    def close(mut self):
        """Cleanly closes the WebSocket connection."""
        if self._conn:
            var conn = self._conn.take()
            try:
                conn^.close()
            except:
                pass
        self.state = .closed
