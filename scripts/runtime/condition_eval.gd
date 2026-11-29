class_name EvaConditionEval
extends RefCounted

const TWO_CHAR_OPS: PackedStringArray = ["==", "!=", ">=", "<="]
const ONE_CHAR_OPS: PackedStringArray = [">", "<"]


static func parse_condition(expr: String) -> Dictionary:
	var trimmed: String = expr.strip_edges()
	if trimmed.is_empty():
		return { "valid": true, "empty": true, "var_id": "", "op": "", "rhs": "" }

	var found: Dictionary = _find_operator_outside_quotes(trimmed)
	var op_idx: int = EvaJsonUtil.get_int(found, "index", -1)
	var op_token: String = EvaJsonUtil.get_str(found, "op", "")
	if op_idx > 0 and not op_token.is_empty():
		var lhs: String = trimmed.substr(0, op_idx).strip_edges()
		var rhs: String = trimmed.substr(op_idx + op_token.length()).strip_edges()
		if lhs.is_empty():
			return { "valid": false, "empty": false, "var_id": "", "op": op_token, "rhs": rhs }
		rhs = _strip_quotes(rhs)
		return { "valid": true, "empty": false, "var_id": lhs, "op": op_token, "rhs": rhs }

	return { "valid": false, "empty": false, "var_id": "", "op": "", "rhs": "" }


static func _find_operator_outside_quotes(text: String) -> Dictionary:
	var in_double: bool = false
	var in_single: bool = false
	var length: int = text.length()
	var i: int = 0
	while i < length:
		var ch: String = text[i]
		if in_double:
			if ch == "\\" and i + 1 < length:
				i += 2
				continue
			if ch == "\"":
				in_double = false
			i += 1
			continue
		if in_single:
			if ch == "\\" and i + 1 < length:
				i += 2
				continue
			if ch == "'":
				in_single = false
			i += 1
			continue

		if ch == "\"":
			in_double = true
			i += 1
			continue
		if ch == "'":
			in_single = true
			i += 1
			continue

		if i + 1 < length:
			var pair: String = text.substr(i, 2)
			if TWO_CHAR_OPS.has(pair):
				return { "index": i, "op": pair }
		if ONE_CHAR_OPS.has(ch):
			return { "index": i, "op": ch }
		i += 1

	return { "index": -1, "op": "" }


static func evaluate(expr: String, vars: Dictionary, var_types: Dictionary) -> bool:
	var parsed: Dictionary = parse_condition(expr)
	if EvaJsonUtil.get_bool(parsed, "empty", false):
		return true
	if not EvaJsonUtil.get_bool(parsed, "valid", false):
		return false

	var var_id: String = EvaJsonUtil.get_str(parsed, "var_id", "")
	var op: String = EvaJsonUtil.get_str(parsed, "op", "")
	var rhs_raw: String = EvaJsonUtil.get_str(parsed, "rhs", "")
	var vtype: String = EvaJsonUtil.get_str(var_types, var_id, VarDef.TYPE_STRING)

	if vtype == VarDef.TYPE_INT or op == ">=" or op == "<=" or op == ">" or op == "<":
		var lhs_num: float = EvaJsonUtil.get_float(vars, var_id, 0.0)
		var rhs_num: float = rhs_raw.to_float() if rhs_raw.is_valid_float() else 0.0
		match op:
			"==":
				return is_equal_approx(lhs_num, rhs_num)
			"!=":
				return not is_equal_approx(lhs_num, rhs_num)
			">=":
				return lhs_num >= rhs_num
			"<=":
				return lhs_num <= rhs_num
			">":
				return lhs_num > rhs_num
			"<":
				return lhs_num < rhs_num
			_:
				return false

	if vtype == VarDef.TYPE_BOOL:
		var lhs_b: bool = EvaJsonUtil.get_bool(vars, var_id, false)
		var rhs_b: bool = _parse_bool(rhs_raw)
		if op == "==":
			return lhs_b == rhs_b
		if op == "!=":
			return lhs_b != rhs_b
		return false

	var lhs_s: String = EvaJsonUtil.get_str(vars, var_id, "")
	if op == "==":
		return lhs_s == rhs_raw
	if op == "!=":
		return lhs_s != rhs_raw
	return false


static func apply_var_op(
	vars: Dictionary,
	var_id: String,
	var_type: String,
	op: String,
	raw_value: String,
) -> void:
	var clean_val: String = _strip_quotes(raw_value.strip_edges())
	match var_type:
		VarDef.TYPE_BOOL:
			vars[var_id] = _parse_bool(clean_val)
		VarDef.TYPE_INT:
			var cur: int = EvaJsonUtil.get_int(vars, var_id, 0)
			var delta: int = (
				clean_val.to_int()
				if clean_val.is_valid_int()
				else roundi(clean_val.to_float())
			)
			match op:
				"=":
					vars[var_id] = delta
				"+=":
					vars[var_id] = cur + delta
				"-=":
					vars[var_id] = cur - delta
				_:
					vars[var_id] = delta
		_:
			var cur_s: String = EvaJsonUtil.get_str(vars, var_id, "")
			if op == "+=":
				vars[var_id] = cur_s + clean_val
			else:
				vars[var_id] = clean_val


static func _strip_quotes(s: String) -> String:
	if s.length() >= 2:
		if (
			(s.begins_with("\"") and s.ends_with("\"")) or (s.begins_with("'") and s.ends_with("'"))
		):
			return s.substr(1, s.length() - 2)
	return s


static func _parse_bool(s: String) -> bool:
	var low: String = s.strip_edges().to_lower()
	return low == "true" or low == "1" or low == "yes"
