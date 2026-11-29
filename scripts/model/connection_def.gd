class_name ConnectionDef
extends RefCounted

var from_node: String = ""
var from_port: int = 0
var to_node: String = ""
var to_port: int = 0


static func create(
	p_from_node: String,
	p_from_port: int,
	p_to_node: String,
	p_to_port: int = 0,
) -> ConnectionDef:
	var conn: ConnectionDef = ConnectionDef.new()
	conn.from_node = p_from_node
	conn.from_port = p_from_port
	conn.to_node = p_to_node
	conn.to_port = p_to_port
	return conn


func matches(p_from_node: String, p_from_port: int, p_to_node: String, p_to_port: int) -> bool:
	return (
		from_node == p_from_node and from_port == p_from_port
		and to_node == p_to_node and to_port == p_to_port
	)


func sort_key() -> String:
	return "%s:%04d->%s:%04d" % [from_node, from_port, to_node, to_port]


func to_dict() -> Dictionary:
	return {
		"from_node": from_node,
		"from_port": from_port,
		"to_node": to_node,
		"to_port": to_port,
	}


static func from_dict(data: Dictionary) -> ConnectionDef:
	return ConnectionDef.create(
		EvaJsonUtil.get_str(data, "from_node", ""),
		EvaJsonUtil.get_int(data, "from_port", 0),
		EvaJsonUtil.get_str(data, "to_node", ""),
		EvaJsonUtil.get_int(data, "to_port", 0),
	)
