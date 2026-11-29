class_name EvaLiveState
extends RefCounted

var vars: Dictionary = { }
var current_episode_id: String = ""
var current_node_id: String = ""
var history: Array[String] = []

var _defaults: Dictionary = { }
var _var_types: Dictionary = { }


func configure_schema(var_defs: Array[VarDef]) -> void:
	_defaults.clear()
	_var_types.clear()
	for vd: VarDef in var_defs:
		_var_types[vd.id] = vd.var_type
		EvaConditionEval.apply_var_op(_defaults, vd.id, vd.var_type, "=", vd.default_value)
	reset()


func reset() -> void:
	vars = _defaults.duplicate(true)
	current_episode_id = ""
	current_node_id = ""
	history.clear()


func get_var_type(var_id: String) -> String:
	return EvaJsonUtil.get_str(_var_types, var_id, VarDef.TYPE_STRING)


func get_var_types() -> Dictionary:
	return _var_types


func get_str(var_id: String, fallback: String = "") -> String:
	return EvaJsonUtil.get_str(vars, var_id, fallback)


func get_int(var_id: String, fallback: int = 0) -> int:
	return EvaJsonUtil.get_int(vars, var_id, fallback)


func get_bool(var_id: String, fallback: bool = false) -> bool:
	return EvaJsonUtil.get_bool(vars, var_id, fallback)


func set_var_value(var_id: String, op: String, raw_value: String) -> String:
	var vtype: String = get_var_type(var_id)
	EvaConditionEval.apply_var_op(vars, var_id, vtype, op, raw_value)
	return EvaJsonUtil.get_str(vars, var_id, "")


func clone() -> EvaLiveState:
	var copy: EvaLiveState = EvaLiveState.new()
	copy._defaults = _defaults.duplicate(true)
	copy._var_types = _var_types.duplicate(true)
	copy.vars = vars.duplicate(true)
	copy.current_episode_id = current_episode_id
	copy.current_node_id = current_node_id
	copy.history = history.duplicate()
	return copy


func to_dict() -> Dictionary:
	return {
		"vars": vars.duplicate(true),
		"current_episode_id": current_episode_id,
		"current_node_id": current_node_id,
		"history": history.duplicate(),
	}


func from_dict(data: Dictionary) -> void:
	vars = _defaults.duplicate(true)
	var saved_vars: Dictionary = EvaJsonUtil.get_dict(data, "vars")
	for key_str: String in saved_vars.keys():
		var vtype: String = get_var_type(key_str)
		EvaConditionEval.apply_var_op(vars, key_str, vtype, "=", str(saved_vars[key_str]))
	current_episode_id = EvaJsonUtil.get_str(data, "current_episode_id", "")
	current_node_id = EvaJsonUtil.get_str(data, "current_node_id", "")
	history = EvaJsonUtil.get_str_array(data, "history")
