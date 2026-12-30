# Copyright Motia LLC and/or licensed to Motia LLC under one or more
# contributor license agreements. Licensed under the Apache License 2.0.
# See LICENSE file for details.
"""JSON value representation preserving null vs absent and int vs float."""

from std.collections import List, Optional


enum JsonKind(Copyable, Movable, Equatable):
    case null
    case bool
    case int
    case float
    case string
    case array
    case object

    def __eq__(self, other: Self) -> Bool:
        match (self, other):
            case (.null, .null):
                return True
            case (.bool, .bool):
                return True
            case (.int, .int):
                return True
            case (.float, .float):
                return True
            case (.string, .string):
                return True
            case (.array, .array):
                return True
            case (.object, .object):
                return True
            case _:
                return False


struct RawJson(Copyable, Movable, Equatable, Writable):
    """Stores a validated raw JSON text snippet verbatim."""

    var text: String

    def __init__(out self, text: String):
        self.text = text

    def __eq__(self, other: Self) -> Bool:
        return self.text == other.text

    def write_to[W: Writer](self, mut writer: W):
        writer.write(self.text)


struct JsonValue(Copyable, Movable):
    """Dynamically typed JSON value with insertion-ordered object fields."""

    var kind: JsonKind
    var _bool: Bool
    var _int: Int64
    var _float: Float64
    var _raw_number: String
    var _str: String
    var _array: List[JsonValue]
    var _keys: List[String]
    var _values: List[JsonValue]

    def __init__(out self):
        self.kind = .null
        self._bool = False
        self._int = 0
        self._float = 0.0
        self._raw_number = ""
        self._str = ""
        self._array = List[JsonValue]()
        self._keys = List[String]()
        self._values = List[JsonValue]()

    @staticmethod
    def null() -> JsonValue:
        return JsonValue()

    @staticmethod
    def from_bool(v: Bool) -> JsonValue:
        var out = JsonValue()
        out.kind = .bool
        out._bool = v
        return out^

    @staticmethod
    def from_int(v: Int64) -> JsonValue:
        var out = JsonValue()
        out.kind = .int
        out._int = v
        out._raw_number = String(v)
        return out^

    @staticmethod
    def from_float(v: Float64, raw: String = "") -> JsonValue:
        var out = JsonValue()
        out.kind = .float
        out._float = v
        if raw.byte_length() > 0:
            out._raw_number = raw
        else:
            out._raw_number = String(v)
        return out^

    @staticmethod
    def from_string(v: String) -> JsonValue:
        var out = JsonValue()
        out.kind = .string
        out._str = v
        return out^

    @staticmethod
    def array() -> JsonValue:
        var out = JsonValue()
        out.kind = .array
        return out^

    @staticmethod
    def object() -> JsonValue:
        var out = JsonValue()
        out.kind = .object
        return out^

    def is_null(self) -> Bool:
        return self.kind == .null

    def is_bool(self) -> Bool:
        return self.kind == .bool

    def is_int(self) -> Bool:
        return self.kind == .int

    def is_float(self) -> Bool:
        return self.kind == .float

    def is_string(self) -> Bool:
        return self.kind == .string

    def is_array(self) -> Bool:
        return self.kind == .array

    def is_object(self) -> Bool:
        return self.kind == .object

    def as_bool(self) raises -> Bool:
        if self.kind != .bool:
            raise Error("JSON value is not a bool")
        return self._bool

    def as_int(self) raises -> Int64:
        if self.kind != .int:
            raise Error("JSON value is not an int")
        return self._int

    def as_float(self) raises -> Float64:
        if self.kind == .float:
            return self._float
        if self.kind == .int:
            return Float64(self._int)
        raise Error("JSON value is not a number")

    def as_string(self) raises -> String:
        if self.kind != .string:
            raise Error("JSON value is not a string")
        return self._str

    def push(mut self, var item: JsonValue) raises:
        if self.kind != .array:
            raise Error("cannot push onto non-array JSON value")
        self._array.append(item^)

    def set(mut self, key: String, var val: JsonValue) raises:
        if self.kind != .object:
            raise Error("cannot set key on non-object JSON value")
        for i in range(len(self._keys)):
            if self._keys[i] == key:
                self._values[i] = val^
                return
        self._keys.append(key)
        self._values.append(val^)

    def has_key(self, key: String) -> Bool:
        if self.kind != .object:
            return False
        for i in range(len(self._keys)):
            if self._keys[i] == key:
                return True
        return False

    def get_index(self, key: String) -> Int:
        """Returns index of `key` in object, or -1 if absent."""
        if self.kind != .object:
            return -1
        for i in range(len(self._keys)):
            if self._keys[i] == key:
                return i
        return -1

    def get(self, key: String) -> Optional[JsonValue]:
        var idx = self.get_index(key)
        if idx < 0:
            return None
        return self._values[idx].copy()

    def get_string(self, key: String) raises -> Optional[String]:
        """Returns Optional[String]: absent OR null yields None."""
        var idx = self.get_index(key)
        if idx < 0 or self._values[idx].is_null():
            return None
        return self._values[idx].as_string()

    def get_required_string(self, key: String) raises -> String:
        var idx = self.get_index(key)
        if idx < 0:
            raise Error("missing required string field: " + key)
        return self._values[idx].as_string()

    def get_bool(self, key: String) raises -> Optional[Bool]:
        var idx = self.get_index(key)
        if idx < 0 or self._values[idx].is_null():
            return None
        return self._values[idx].as_bool()

    def get_int(self, key: String) raises -> Optional[Int64]:
        var idx = self.get_index(key)
        if idx < 0 or self._values[idx].is_null():
            return None
        return self._values[idx].as_int()

    def get_float(self, key: String) raises -> Optional[Float64]:
        var idx = self.get_index(key)
        if idx < 0 or self._values[idx].is_null():
            return None
        return self._values[idx].as_float()

    def get_string_list(self, key: String) raises -> Optional[List[String]]:
        var idx = self.get_index(key)
        if idx < 0 or self._values[idx].is_null():
            return None
        var arr = self._values[idx].copy()
        if not arr.is_array():
            raise Error("field is not an array: " + key)
        var out = List[String](capacity=len(arr._array))
        for i in range(len(arr._array)):
            out.append(arr._array[i].as_string())
        return out^


def json_equal(a: JsonValue, b: JsonValue) -> Bool:
    """Structural JSON equality (ignores object key ordering and whitespace)."""
    if a.kind != b.kind:
        return False
    match a.kind:
        case .null:
            return True
        case .bool:
            return a._bool == b._bool
        case .int:
            return a._int == b._int
        case .float:
            return a._float == b._float
        case .string:
            return a._str == b._str
        case .array:
            if len(a._array) != len(b._array):
                return False
            for i in range(len(a._array)):
                if not json_equal(a._array[i], b._array[i]):
                    return False
            return True
        case .object:
            if len(a._keys) != len(b._keys):
                return False
            for i in range(len(a._keys)):
                var idx = b.get_index(a._keys[i])
                if idx < 0:
                    return False
                if not json_equal(a._values[i], b._values[idx]):
                    return False
            return True
