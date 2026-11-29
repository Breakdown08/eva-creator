class_name LauncherJson
extends RefCounted
## Typed accessors over untrusted JSON dictionaries.


static func parse(text: String) -> Variant:
	var parser: JSON = JSON.new()
	var err: Error = parser.parse(text)
	if err != OK:
		return null
	return parser.data


static func get_str(dict: Dictionary, key: String, fallback: String = "") -> String:
	if not dict.has(key) or typeof(dict[key]) != TYPE_STRING:
		return fallback
	var value: String = dict[key]
	return value


static func get_bool(dict: Dictionary, key: String, fallback: bool = false) -> bool:
	if not dict.has(key) or typeof(dict[key]) != TYPE_BOOL:
		return fallback
	var value: bool = dict[key]
	return value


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
	return fallback


static func get_dict(dict: Dictionary, key: String) -> Dictionary:
	if not dict.has(key) or typeof(dict[key]) != TYPE_DICTIONARY:
		return { }
	var value: Dictionary = dict[key]
	return value


static func get_array(dict: Dictionary, key: String) -> Array:
	if not dict.has(key) or typeof(dict[key]) != TYPE_ARRAY:
		return []
	var value: Array = dict[key]
	return value
