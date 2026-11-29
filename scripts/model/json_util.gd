class_name EvaJsonUtil
extends RefCounted


static func parse_dict(text: String) -> Dictionary:
	var trimmed: String = text.strip_edges()
	if trimmed.is_empty():
		return { }
	var parser: JSON = JSON.new()
	var err: Error = parser.parse(trimmed)
	if err != OK:
		return { }
	if typeof(parser.data) == TYPE_DICTIONARY:
		var out: Dictionary = parser.data
		return out
	return { }


static func is_valid_json_object(text: String) -> bool:
	var trimmed: String = text.strip_edges()
	if trimmed.is_empty():
		return true
	var parser: JSON = JSON.new()
	var err: Error = parser.parse(trimmed)
	if err != OK:
		return false
	return typeof(parser.data) == TYPE_DICTIONARY


static func get_str(dict: Dictionary, key: String, fallback: String = "") -> String:
	if not dict.has(key):
		return fallback
	if dict[key] == null:
		return fallback
	return str(dict[key])


static func get_int(dict: Dictionary, key: String, fallback: int = 0) -> int:
	if not dict.has(key):
		return fallback
	var t: int = typeof(dict[key])
	if t == TYPE_INT:
		var iv: int = dict[key]
		return iv
	if t == TYPE_FLOAT:
		var fv: float = dict[key]
		return roundi(fv)
	if t == TYPE_STRING:
		var raw: String = str(dict[key]).strip_edges()
		if raw.is_valid_int():
			return raw.to_int()
		if raw.is_valid_float():
			return roundi(raw.to_float())
	return fallback


static func get_float(dict: Dictionary, key: String, fallback: float = 0.0) -> float:
	if not dict.has(key):
		return fallback
	var t: int = typeof(dict[key])
	if t == TYPE_FLOAT:
		var fv: float = dict[key]
		return fv
	if t == TYPE_INT:
		var iv: int = dict[key]
		return float(iv)
	if t == TYPE_STRING:
		var raw: String = str(dict[key]).strip_edges()
		if raw.is_valid_float():
			return raw.to_float()
	return fallback


static func get_bool(dict: Dictionary, key: String, fallback: bool = false) -> bool:
	if not dict.has(key):
		return fallback
	var t: int = typeof(dict[key])
	if t == TYPE_BOOL:
		var bv: bool = dict[key]
		return bv
	if t == TYPE_INT:
		var iv: int = dict[key]
		return iv != 0
	if t == TYPE_STRING:
		var low: String = str(dict[key]).strip_edges().to_lower()
		if low == "true" or low == "1" or low == "yes":
			return true
		if low == "false" or low == "0" or low == "no":
			return false
	return fallback


static func get_dict(dict: Dictionary, key: String) -> Dictionary:
	if not dict.has(key):
		return { }
	if typeof(dict[key]) == TYPE_DICTIONARY:
		var sub: Dictionary = dict[key]
		return sub
	return { }


static func get_str_array(dict: Dictionary, key: String) -> Array[String]:
	var result: Array[String] = []
	if not dict.has(key):
		return result
	if typeof(dict[key]) == TYPE_ARRAY:
		var arr: Array = dict[key]
		for i: int in range(arr.size()):
			result.append(str(arr[i]))
	return result


static func get_dict_array(dict: Dictionary, key: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if not dict.has(key):
		return result
	if typeof(dict[key]) == TYPE_ARRAY:
		var arr: Array = dict[key]
		for i: int in range(arr.size()):
			if typeof(arr[i]) == TYPE_DICTIONARY:
				var item: Dictionary = arr[i]
				result.append(item)
	return result
