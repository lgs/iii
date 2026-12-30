# Copyright Motia LLC and/or licensed to Motia LLC under one or more
# contributor license agreements. Licensed under the Apache License 2.0.
# See LICENSE file for details.
"""Arena-based filter compiler and evaluator matching crates/iii-filter."""

from std.collections import List, Optional
from std.math import abs
from iii.internal.json import JsonValue, parse_json
from .value import (
    FILTER_MAX_DEPTH,
    FILTER_MAX_NODES,
    FILTER_MAX_SET_ITEMS,
    FILTER_MAX_ENCODED_BYTES,
    FILTER_MAX_SAFE_LITERAL,
    FILTER_MAX_SAFE_LITERAL_F64,
    FILTER_MAX_LITERAL_DEPTH,
    json_as_number_f64,
    filter_json_equal,
    string_cmp_codepoints,
    fits_encoded_json,
    check_filter_text,
)
from .path import FilterPath, parse_filter_path, resolve_filter_path
from .terms import ScalarKey, IndexTerm


enum FilterNodeKind(Copyable, Movable, Equatable):
    case and_node
    case or_node
    case not_node
    case path_node

    def __eq__(self, other: Self) -> Bool:
        match (self, other):
            case (.and_node, .and_node):
                return True
            case (.or_node, .or_node):
                return True
            case (.not_node, .not_node):
                return True
            case (.path_node, .path_node):
                return True
            case _:
                return False


enum OpKind(Copyable, Movable, Equatable):
    case eq
    case ne
    case in_op
    case nin
    case gt
    case gte
    case lt
    case lte
    case exists
    case prefix
    case any_ops
    case any_filter

    def __eq__(self, other: Self) -> Bool:
        match (self, other):
            case (.eq, .eq):
                return True
            case (.ne, .ne):
                return True
            case (.in_op, .in_op):
                return True
            case (.nin, .nin):
                return True
            case (.gt, .gt):
                return True
            case (.gte, .gte):
                return True
            case (.lt, .lt):
                return True
            case (.lte, .lte):
                return True
            case (.exists, .exists):
                return True
            case (.prefix, .prefix):
                return True
            case (.any_ops, .any_ops):
                return True
            case (.any_filter, .any_filter):
                return True
            case _:
                return False


struct OpClause(Copyable, Movable):
    var kind: OpKind
    var lit: JsonValue
    var set_items: List[JsonValue]
    var bound_is_str: Bool
    var bound_num: Float64
    var bound_str: String
    var exists_want: Bool
    var child_ops: List[Int]  # indices into CompiledFilter.ops
    var child_node: Int  # index into CompiledFilter.nodes

    def __init__(out self, kind: OpKind):
        self.kind = kind.copy()
        self.lit = JsonValue.null()
        self.set_items = List[JsonValue]()
        self.bound_is_str = False
        self.bound_num = 0.0
        self.bound_str = ""
        self.exists_want = False
        self.child_ops = List[Int]()
        self.child_node = -1


struct FilterNode(Copyable, Movable):
    var kind: FilterNodeKind
    var children: List[Int]  # indices into CompiledFilter.nodes
    var path_idx: Int
    var op_indices: List[Int]

    def __init__(out self, kind: FilterNodeKind):
        self.kind = kind.copy()
        self.children = List[Int]()
        self.path_idx = -1
        self.op_indices = List[Int]()


def _is_value_operator(name: String) -> Bool:
    return (
        name == "$eq"
        or name == "$ne"
        or name == "$in"
        or name == "$nin"
        or name == "$gt"
        or name == "$gte"
        or name == "$lt"
        or name == "$lte"
        or name == "$exists"
        or name == "$prefix"
        or name == "$any"
    )


def _check_number_literal(v: JsonValue, path: String, op_name: String) raises:
    if v.kind == .int:
        if v._int < -FILTER_MAX_SAFE_LITERAL or v._int > FILTER_MAX_SAFE_LITERAL:
            raise Error(
                "INVALID_FILTER: number outside +/-2^53 in " + path + " " + op_name
            )
    elif v.kind == .float:
        if abs(v._float) > FILTER_MAX_SAFE_LITERAL_F64:
            raise Error(
                "INVALID_FILTER: number outside +/-2^53 in " + path + " " + op_name
            )
    else:
        raise Error("INVALID_FILTER: expected number in " + path + " " + op_name)


def _check_literal(v: JsonValue, path: String, op_name: String, depth: Int) raises:
    match v.kind:
        case .int:
            _check_number_literal(v, path, op_name)
        case .float:
            _check_number_literal(v, path, op_name)
        case .array:
            if depth + 1 > FILTER_MAX_LITERAL_DEPTH:
                raise Error(
                    "INVALID_FILTER: literal exceeds max depth 32 in "
                    + path
                    + " "
                    + op_name
                )
            for i in range(len(v._array)):
                _check_literal(v._array[i], path, op_name, depth + 1)
        case .object:
            if depth + 1 > FILTER_MAX_LITERAL_DEPTH:
                raise Error(
                    "INVALID_FILTER: literal exceeds max depth 32 in "
                    + path
                    + " "
                    + op_name
                )
            for i in range(len(v._keys)):
                _check_literal(v._values[i], path, op_name, depth + 1)
        case _:
            pass


def _append_terms(
    mut terms: List[IndexTerm], path: FilterPath, ops_obj: JsonValue
):
    var eq_idx = ops_obj.get_index("$eq")
    if eq_idx >= 0:
        var sk = ScalarKey.from_json(ops_obj._values[eq_idx])
        if sk:
            var vals = List[ScalarKey]()
            vals.append(sk.value().copy())
            terms.append(IndexTerm(path.copy(), vals^))

    var in_idx = ops_obj.get_index("$in")
    if in_idx >= 0 and ops_obj._values[in_idx].is_array():
        var arr = ops_obj._values[in_idx].copy()
        if len(arr._array) > 0:
            var vals = List[ScalarKey]()
            var all_scalar = True
            for i in range(len(arr._array)):
                var sk = ScalarKey.from_json(arr._array[i])
                if not sk:
                    all_scalar = False
                    break
                var candidate = sk.value().copy()
                var dup = False
                for j in range(len(vals)):
                    if vals[j] == candidate:
                        dup = True
                        break
                if not dup:
                    vals.append(candidate^)
            if all_scalar:
                terms.append(IndexTerm(path.copy(), vals^))


struct CompiledFilter(Copyable, Movable):
    """Immutable compiled filter backed by flat index arenas."""

    var nodes: List[FilterNode]
    var ops: List[OpClause]
    var paths: List[FilterPath]
    var root_node: Int
    var node_count: Int
    var match_all: Bool
    var terms: List[IndexTerm]

    def __init__(out self):
        self.nodes = List[FilterNode]()
        self.ops = List[OpClause]()
        self.paths = List[FilterPath]()
        self.root_node = -1
        self.node_count = 0
        self.match_all = True
        self.terms = List[IndexTerm]()

    def _take_node_budget(mut self) raises:
        self.node_count += 1
        if self.node_count > FILTER_MAX_NODES:
            raise Error("INVALID_FILTER: more than 64 operator / clause nodes")

    def _add_node(mut self, var node: FilterNode) -> Int:
        var idx = len(self.nodes)
        self.nodes.append(node^)
        return idx

    def _add_op(mut self, var op: OpClause) -> Int:
        var idx = len(self.ops)
        self.ops.append(op^)
        return idx

    def _add_path(mut self, var path: FilterPath) -> Int:
        var idx = len(self.paths)
        self.paths.append(path^)
        return idx

    def _compile_op(
        mut self,
        path_raw: String,
        name: String,
        operand: JsonValue,
        depth: Int,
    ) raises -> Int:
        self._take_node_budget()
        if name == "$eq":
            _check_literal(operand, path_raw, name, 0)
            var op = OpClause(.eq)
            op.lit = operand.copy()
            return self._add_op(op^)
        if name == "$ne":
            _check_literal(operand, path_raw, name, 0)
            var op = OpClause(.ne)
            op.lit = operand.copy()
            return self._add_op(op^)
        if name == "$in" or name == "$nin":
            if not operand.is_array():
                raise Error("INVALID_FILTER: " + name + " expects an array")
            if len(operand._array) > FILTER_MAX_SET_ITEMS:
                raise Error("INVALID_FILTER: " + name + " exceeds 256 items")
            var op = OpClause(.in_op if name == "$in" else .nin)
            for i in range(len(operand._array)):
                _check_literal(operand._array[i], path_raw, name, 0)
                op.set_items.append(operand._array[i].copy())
            return self._add_op(op^)
        if name == "$gt" or name == "$gte" or name == "$lt" or name == "$lte":
            var kind: OpKind
            if name == "$gt":
                kind = .gt
            elif name == "$gte":
                kind = .gte
            elif name == "$lt":
                kind = .lt
            else:
                kind = .lte
            var op = OpClause(kind)
            if operand.kind == .string:
                op.bound_is_str = True
                op.bound_str = operand._str
            elif operand.kind == .int or operand.kind == .float:
                _check_number_literal(operand, path_raw, name)
                op.bound_is_str = False
                op.bound_num = json_as_number_f64(operand)[0]
            else:
                raise Error(
                    "INVALID_FILTER: " + name + " takes a number or a string"
                )
            return self._add_op(op^)
        if name == "$exists":
            if not operand.is_bool():
                raise Error("INVALID_FILTER: $exists takes a boolean")
            var op = OpClause(.exists)
            op.exists_want = operand._bool
            return self._add_op(op^)
        if name == "$prefix":
            if not operand.is_string():
                raise Error("INVALID_FILTER: $prefix takes a string")
            var op = OpClause(.prefix)
            op.bound_str = operand._str
            return self._add_op(op^)
        if name == "$any":
            return self._compile_any(path_raw, operand, depth)
        if name == "$and" or name == "$or" or name == "$not":
            raise Error(
                "INVALID_FILTER: " + name + " is not a value operator"
            )
        raise Error("INVALID_FILTER: unknown operator " + name)

    def _compile_operator_object(
        mut self, path_raw: String, obj: JsonValue, depth: Int
    ) raises -> List[Int]:
        if not obj.is_object():
            raise Error(
                "INVALID_FILTER: expected operator object for path " + path_raw
            )
        if len(obj._keys) == 0:
            raise Error("INVALID_FILTER: empty operator object for " + path_raw)
        for i in range(len(obj._keys)):
            if not obj._keys[i].startswith("$"):
                raise Error(
                    "INVALID_FILTER: literal shorthand not allowed for "
                    + path_raw
                )
        var out = List[Int](capacity=len(obj._keys))
        for i in range(len(obj._keys)):
            var idx = self._compile_op(
                path_raw, obj._keys[i], obj._values[i], depth
            )
            out.append(idx)
        return out^

    def _compile_any(
        mut self, path_raw: String, operand: JsonValue, depth: Int
    ) raises -> Int:
        if not operand.is_object():
            raise Error("INVALID_FILTER: $any expects an object")
        if depth + 1 > FILTER_MAX_DEPTH:
            raise Error("INVALID_FILTER: filters nested deeper than 8 levels")
        var all_ops = len(operand._keys) > 0
        for i in range(len(operand._keys)):
            if not _is_value_operator(operand._keys[i]):
                all_ops = False
                break
        if all_ops:
            var op = OpClause(.any_ops)
            for i in range(len(operand._keys)):
                var sub = self._compile_op(
                    path_raw, operand._keys[i], operand._values[i], depth + 1
                )
                op.child_ops.append(sub)
            return self._add_op(op^)
        var op = OpClause(.any_filter)
        op.child_node = self._compile_filter_node(operand, depth + 1, True, False)
        return self._add_op(op^)

    def _compile_filter_node(
        mut self, src: JsonValue, depth: Int, in_any: Bool, collect_terms: Bool
    ) raises -> Int:
        if depth > FILTER_MAX_DEPTH:
            raise Error("INVALID_FILTER: filters nested deeper than 8 levels")
        if not src.is_object():
            raise Error("INVALID_FILTER: a filter must be a JSON object")

        var clauses = List[Int]()
        var pending = List[JsonValue]()
        pending.append(src.copy())

        while len(pending) > 0:
            var cur = pending.pop()
            if not cur.is_object():
                raise Error("INVALID_FILTER: a filter must be a JSON object")
            for i in range(len(cur._keys)):
                var key = cur._keys[i]
                var val = cur._values[i].copy()
                if key == "$and":
                    if not val.is_array() or len(val._array) == 0:
                        raise Error(
                            "INVALID_FILTER: $and takes a non-empty array"
                        )
                    for j in range(len(val._array) - 1, -1, -1):
                        pending.append(val._array[j].copy())
                elif key == "$or":
                    self._take_node_budget()
                    if not val.is_array() or len(val._array) == 0:
                        raise Error(
                            "INVALID_FILTER: $or takes a non-empty array"
                        )
                    var or_node = FilterNode(.or_node)
                    for j in range(len(val._array)):
                        var child_idx = self._compile_filter_node(
                            val._array[j], depth + 1, in_any, False
                        )
                        or_node.children.append(child_idx)
                    clauses.append(self._add_node(or_node^))
                elif key == "$not":
                    self._take_node_budget()
                    if not val.is_object():
                        raise Error("INVALID_FILTER: $not takes a filter object")
                    var child_idx = self._compile_filter_node(
                        val, depth + 1, in_any, False
                    )
                    var not_node = FilterNode(.not_node)
                    not_node.children.append(child_idx)
                    clauses.append(self._add_node(not_node^))
                elif _is_value_operator(key):
                    raise Error(
                        "INVALID_FILTER: value operator "
                        + key
                        + " requires a path"
                    )
                elif key.startswith("$"):
                    raise Error("INVALID_FILTER: unknown operator " + key)
                else:
                    var p = parse_filter_path(key, in_any)
                    var op_indices = self._compile_operator_object(
                        key, val, depth
                    )
                    if collect_terms:
                        _append_terms(self.terms, p, val)
                    var p_idx = self._add_path(p^)
                    var pnode = FilterNode(.path_node)
                    pnode.path_idx = p_idx
                    pnode.op_indices = op_indices^
                    clauses.append(self._add_node(pnode^))

        var and_node = FilterNode(.and_node)
        and_node.children = clauses^
        return self._add_node(and_node^)

    def _eval_op(
        self,
        op_idx: Int,
        val: Optional[JsonValue],
        doc: JsonValue,
    ) -> Bool:
        var op = self.ops[op_idx].copy()
        var present = Bool(val)
        match op.kind:
            case .exists:
                return present == op.exists_want
            case .eq:
                if not present:
                    return False
                return filter_json_equal(val.value(), op.lit)
            case .ne:
                if not present:
                    return True
                return not filter_json_equal(val.value(), op.lit)
            case .in_op:
                if not present:
                    return False
                var target = val.value().copy()
                for i in range(len(op.set_items)):
                    if filter_json_equal(target, op.set_items[i]):
                        return True
                return False
            case .nin:
                if not present:
                    return True
                var target = val.value().copy()
                for i in range(len(op.set_items)):
                    if filter_json_equal(target, op.set_items[i]):
                        return False
                return True
            case .gt:
                return self._eval_cmp(op, val, 1, False)
            case .gte:
                return self._eval_cmp(op, val, 1, True)
            case .lt:
                return self._eval_cmp(op, val, -1, False)
            case .lte:
                return self._eval_cmp(op, val, -1, True)
            case .prefix:
                if not present or not val.value().is_string():
                    return False
                return val.value()._str.startswith(op.bound_str)
            case .any_ops:
                if not present or not val.value().is_array():
                    return False
                var arr = val.value().copy()
                for i in range(len(arr._array)):
                    var elem = Optional[JsonValue](arr._array[i].copy())
                    var ok = True
                    for j in range(len(op.child_ops)):
                        if not self._eval_op(op.child_ops[j], elem, doc):
                            ok = False
                            break
                    if ok:
                        return True
                return False
            case .any_filter:
                if not present or not val.value().is_array():
                    return False
                var arr = val.value().copy()
                for i in range(len(arr._array)):
                    if self._eval_node(
                        op.child_node, doc, Optional[JsonValue](arr._array[i].copy())
                    ):
                        return True
                return False

    def _eval_cmp(
        self,
        op: OpClause,
        val: Optional[JsonValue],
        want_sign: Int,
        allow_eq: Bool,
    ) -> Bool:
        if not val:
            return False
        var v = val.value().copy()
        var cmp: Int
        if op.bound_is_str:
            if not v.is_string():
                return False
            cmp = string_cmp_codepoints(v._str, op.bound_str)
        else:
            var num = json_as_number_f64(v)
            if not num[1]:
                return False
            if num[0] < op.bound_num:
                cmp = -1
            elif num[0] > op.bound_num:
                cmp = 1
            else:
                cmp = 0
        if allow_eq and cmp == 0:
            return True
        return cmp == want_sign

    def _eval_node(
        self, node_idx: Int, doc: JsonValue, at_elem: Optional[JsonValue]
    ) -> Bool:
        var node = self.nodes[node_idx].copy()
        match node.kind:
            case .and_node:
                for i in range(len(node.children)):
                    if not self._eval_node(node.children[i], doc, at_elem):
                        return False
                return True
            case .or_node:
                for i in range(len(node.children)):
                    if self._eval_node(node.children[i], doc, at_elem):
                        return True
                return False
            case .not_node:
                return not self._eval_node(node.children[0], doc, at_elem)
            case .path_node:
                var resolved = resolve_filter_path(
                    self.paths[node.path_idx], doc, at_elem
                )
                for i in range(len(node.op_indices)):
                    if not self._eval_op(node.op_indices[i], resolved, doc):
                        return False
                return True

    def matches(self, doc: JsonValue) -> Bool:
        if self.match_all:
            return True
        return self._eval_node(self.root_node, doc, None)


def compile_filter_value(src: JsonValue, check_size: Bool = True) raises -> CompiledFilter:
    """Validates and compiles a parsed JSON filter object."""
    if not src.is_object():
        raise Error("INVALID_FILTER: a filter must be a JSON object")
    if check_size and not fits_encoded_json(src, FILTER_MAX_ENCODED_BYTES):
        raise Error("INVALID_FILTER: filter exceeds 8192 bytes encoded")
    var f = CompiledFilter()
    f.root_node = f._compile_filter_node(src, 1, False, True)
    var root = f.nodes[f.root_node].copy()
    f.match_all = root.kind == .and_node and len(root.children) == 0
    return f^


def parse_filter(raw_json: String) raises -> CompiledFilter:
    """Validates and compiles a filter given as JSON text (enforces size limit)."""
    check_filter_text(raw_json)
    var val = parse_json(raw_json)
    return compile_filter_value(val, True)


def parse_filter_normalized(raw_json: String) raises -> CompiledFilter:
    """Validates and compiles a normalized filter (skips encoded size limit)."""
    check_filter_text(raw_json)
    var val = parse_json(raw_json)
    return compile_filter_value(val, False)
