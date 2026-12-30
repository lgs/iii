# Copyright Motia LLC and/or licensed to Motia LLC under one or more
# contributor license agreements. Licensed under the Apache License 2.0.
# See LICENSE file for details.
"""Worker registration metadata builder for `engine::workers::register`."""

from std.collections import Optional, List
from std.ffi import external_call, c_int
from std.sys.info import CompilationTarget
from .constants import SDK_RUNTIME, SDK_VERSION, default_worker_features
from .internal.json import JsonValue


def _os_name() -> String:
    if CompilationTarget.is_linux():
        return "linux"
    if CompilationTarget.is_macos():
        return "darwin"
    return "unknown"


def _get_pid() -> Int64:
    return Int64(external_call["getpid", c_int]())


def build_worker_register_payload(
    name: String,
    namespace: Optional[String] = None,
    features: Optional[List[String]] = None,
) raises -> JsonValue:
    """Builds the `data` object for the `engine::workers::register` void call."""
    var obj = JsonValue.object()
    obj.set("runtime", JsonValue.from_string(SDK_RUNTIME))
    obj.set("version", JsonValue.from_string(SDK_VERSION))
    obj.set("name", JsonValue.from_string(name))
    obj.set("os", JsonValue.from_string(_os_name()))
    obj.set("pid", JsonValue.from_int(_get_pid()))
    if namespace:
        obj.set("namespace", JsonValue.from_string(namespace.value()))

    var feat_list: List[String]
    if features:
        feat_list = features.value().copy()
    else:
        feat_list = default_worker_features()
    var feat_arr = JsonValue.array()
    for i in range(len(feat_list)):
        feat_arr.push(JsonValue.from_string(feat_list[i]))
    obj.set("features", feat_arr^)
    return obj^
