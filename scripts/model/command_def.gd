class_name CommandDef
extends RefCounted

var id: String = ""
var description: String = ""
var mock_outputs: Array[Dictionary] = []


static func create(
	p_id: String,
	p_description: String = "",
	p_mock_outputs: Array[Dictionary] = [],
) -> CommandDef:
	var item: CommandDef = CommandDef.new()
	item.id = p_id
	item.description = p_description
	for entry: Dictionary in p_mock_outputs:
		item.mock_outputs.append(entry.duplicate(true))
	return item


func to_dict() -> Dictionary:
	var mocks_out: Array[Dictionary] = []
	for entry: Dictionary in mock_outputs:
		var label: String = EvaJsonUtil.get_str(entry, "label", "")
		var vars_dict: Dictionary = EvaJsonUtil.get_dict(entry, "vars").duplicate(true)
		mocks_out.append({ "label": label, "vars": vars_dict })
	return { "id": id, "description": description, "mock_outputs": mocks_out }


static func from_dict(data: Dictionary) -> CommandDef:
	var item: CommandDef = CommandDef.new()
	item.id = EvaJsonUtil.get_str(data, "id", "")
	item.description = EvaJsonUtil.get_str(data, "description", "")
	var raw_mocks: Array[Dictionary] = EvaJsonUtil.get_dict_array(data, "mock_outputs")
	for entry: Dictionary in raw_mocks:
		var label: String = EvaJsonUtil.get_str(entry, "label", "")
		var vars_raw: Dictionary = EvaJsonUtil.get_dict(entry, "vars")
		var vars_clean: Dictionary = { }
		for k: String in vars_raw.keys():
			var t: int = typeof(vars_raw[k])
			if t == TYPE_FLOAT:
				var fv: float = vars_raw[k]
				if is_equal_approx(fv, roundf(fv)):
					vars_clean[k] = roundi(fv)
				else:
					vars_clean[k] = fv
			else:
				vars_clean[k] = vars_raw[k]
		item.mock_outputs.append({ "label": label, "vars": vars_clean })
	return item
