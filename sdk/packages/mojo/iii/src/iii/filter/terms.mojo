# Copyright Motia LLC and/or licensed to Motia LLC under one or more
# contributor license agreements. Licensed under the Apache License 2.0.
# See LICENSE file for details.
"""Scalar index keys and extracted top-level equality terms for filter_index."""

from std.collections import List, Optional
from std.math import isnan, isinf
from iii.internal.json import JsonValue
from .path import FilterPath


enum ScalarKind(Copyable, Movable, Equatable):
    case null
    case bool
    case number
    case string

    def __eq__(self, other: Self) -> Bool:
        match (self, other):
            case (.null, .null):
                return True
            case (.bool, .bool):
                return True
            case (.number, .number):
                return True
            case (.string, .string):
                return True
            case _:
                return False


struct ScalarKey(Copyable, Movable, Equatable):
    """Canonical scalar value for equality indexing (-0.0 normalized to 0.0)."""

    var kind: ScalarKind
    var bool_val: Bool
    var num_val: Float64
    var str_val: String

    def __init__(
        out self,
        kind: ScalarKind,
        bool_val: Bool = False,
        num_val: Float64 = 0.0,
        str_val: String = "",
    ):
        self.kind = kind.copy()
        self.bool_val = bool_val
        self.num_val = num_val
        self.str_val = str_val

    @staticmethod
    def from_json(v: JsonValue) -> Optional[ScalarKey]:
        match v.kind:
            case .null:
                return ScalarKey(.null)
            case .bool:
                return ScalarKey(.bool, bool_val=v._bool)
            case .int:
                var f = Float64(v._int)
                if f == 0.0:
                    f = 0.0
                return ScalarKey(.number, num_val=f)
            case .float:
                if isnan(v._float) or isinf(v._float):
                    return None
                var f = v._float
                if f == 0.0:
                    f = 0.0
                return ScalarKey(.number, num_val=f)
            case .string:
                return ScalarKey(.string, str_val=v._str)
            case _:
                return None

    def __eq__(self, other: Self) -> Bool:
        if self.kind != other.kind:
            return False
        match self.kind:
            case .null:
                return True
            case .bool:
                return self.bool_val == other.bool_val
            case .number:
                return self.num_val == other.num_val
            case .string:
                return self.str_val == other.str_val


struct IndexTerm(Copyable, Movable):
    """One top-level `$and` equality condition (`$eq` scalar or `$in` of scalars)."""

    var path: FilterPath
    var path_key: String
    var values: List[ScalarKey]

    def __init__(out self, var path: FilterPath, var values: List[ScalarKey]):
        self.path_key = path.index_key()
        self.path = path^
        self.values = values^
