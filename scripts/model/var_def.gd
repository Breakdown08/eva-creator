class_name VarDef
extends RefCounted

const TYPE_BOOL: String = "bool"
const TYPE_INT: String = "int"
const TYPE_STRING: String = "string"
const VALID_TYPES: PackedStringArray = [TYPE_BOOL, TYPE_INT, TYPE_STRING]

var id: String = ""
var var_type: String = TYPE_STRING
var default_value: String = ""


static func create(p_id: String, p_var_type: String, p_default_value: String) -> VarDef:
	var item: VarDef = VarDef.new()
	item.id = p_id
	item.var_type = p_var_type if VALID_TYPES.has(p_var_type) else TYPE_STRING
	item.default_value = p_default_value
	return item


func to_dict() -> Dictionary:
	return { "id": id, "var_type": var_type, "default_value": default_value }


static func from_dict(data: Dictionary) -> VarDef:
	var raw_type: String = EvaJsonUtil.get_str(data, "var_type", TYPE_STRING)
	var item: VarDef = VarDef.new()
	item.id = EvaJsonUtil.get_str(data, "id", "")
	item.var_type = raw_type if VALID_TYPES.has(raw_type) else TYPE_STRING
	item.default_value = EvaJsonUtil.get_str(data, "default_value", "")
	return item
