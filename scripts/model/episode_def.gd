class_name EpisodeDef
extends RefCounted

var id: String = ""
var title: String = ""
var nodes: Array[NodeDef] = []
var connections: Array[ConnectionDef] = []


static func create(p_id: String, p_title: String = "") -> EpisodeDef:
	var ep: EpisodeDef = EpisodeDef.new()
	ep.id = p_id
	ep.title = p_title if not p_title.is_empty() else p_id
	return ep


func get_node_by_id(node_id: String) -> NodeDef:
	for n: NodeDef in nodes:
		if n.id == node_id:
			return n
	return null


func has_node(node_id: String) -> bool:
	return get_node_by_id(node_id) != null


func get_start_nodes() -> Array[NodeDef]:
	var result: Array[NodeDef] = []
	for n: NodeDef in nodes:
		if n.node_type == NodeDef.TYPE_START:
			result.append(n)
	return result


func get_outgoing(node_id: String, from_port: int) -> Array[ConnectionDef]:
	var result: Array[ConnectionDef] = []
	for conn: ConnectionDef in connections:
		if conn.from_node == node_id and conn.from_port == from_port:
			result.append(conn)
	return result


func get_first_outgoing_target(node_id: String, from_port: int) -> String:
	for conn: ConnectionDef in connections:
		if conn.from_node == node_id and conn.from_port == from_port:
			return conn.to_node
	return ""


func add_connection(from_node: String, from_port: int, to_node: String, to_port: int = 0) -> bool:
	if from_node == to_node:
		return false
	if not has_node(from_node) or not has_node(to_node):
		return false
	# Enforce single outgoing connection per output port to keep graph deterministic
	remove_outgoing_from_port(from_node, from_port)
	connections.append(ConnectionDef.create(from_node, from_port, to_node, to_port))
	return true


func remove_connection(from_node: String, from_port: int, to_node: String, to_port: int) -> bool:
	for i: int in range(connections.size() - 1, -1, -1):
		if connections[i].matches(from_node, from_port, to_node, to_port):
			connections.remove_at(i)
			return true
	return false


func remove_outgoing_from_port(from_node: String, from_port: int) -> void:
	for i: int in range(connections.size() - 1, -1, -1):
		if connections[i].from_node == from_node and connections[i].from_port == from_port:
			connections.remove_at(i)


func remove_node(node_id: String) -> bool:
	var found: bool = false
	for i: int in range(nodes.size() - 1, -1, -1):
		if nodes[i].id == node_id:
			nodes.remove_at(i)
			found = true
			break
	if not found:
		return false
	for i: int in range(connections.size() - 1, -1, -1):
		var c: ConnectionDef = connections[i]
		if c.from_node == node_id or c.to_node == node_id:
			connections.remove_at(i)
	return true


static func is_valid_id(raw_id: String) -> bool:
	var clean: String = raw_id.strip_edges()
	if clean.is_empty():
		return false
	for i: int in range(clean.length()):
		var code: int = clean.unicode_at(i)
		var is_upper: bool = code >= 65 and code <= 90
		var is_lower: bool = code >= 97 and code <= 122
		var is_digit: bool = code >= 48 and code <= 57
		var is_sep: bool = code == 95 or code == 45
		if not (is_upper or is_lower or is_digit or is_sep):
			return false
	return true


func rename_node(old_id: String, new_id: String) -> bool:
	var clean: String = new_id.strip_edges()
	if not is_valid_id(clean) or clean == old_id or has_node(clean):
		return false
	var target: NodeDef = get_node_by_id(old_id)
	if target == null:
		return false
	target.id = clean
	for c: ConnectionDef in connections:
		if c.from_node == old_id:
			c.from_node = clean
		if c.to_node == old_id:
			c.to_node = clean
	return true


func remove_output_port_and_shift(node_id: String, removed_port: int) -> void:
	for i: int in range(connections.size() - 1, -1, -1):
		var c: ConnectionDef = connections[i]
		if c.from_node == node_id:
			if c.from_port == removed_port:
				connections.remove_at(i)
			elif c.from_port > removed_port:
				c.from_port -= 1
	prune_invalid_port_connections(node_id)


func prune_invalid_port_connections(node_id: String) -> void:
	var n: NodeDef = get_node_by_id(node_id)
	if n == null:
		return
	var max_ports: int = n.get_output_port_count()
	for i: int in range(connections.size() - 1, -1, -1):
		var c: ConnectionDef = connections[i]
		if c.from_node == node_id and (c.from_port < 0 or c.from_port >= max_ports):
			connections.remove_at(i)


func generate_node_id(prefix: String) -> String:
	var clean_prefix: String = prefix.to_lower().strip_edges()
	if clean_prefix.is_empty():
		clean_prefix = "node"
	if not has_node(clean_prefix):
		return clean_prefix
	var idx: int = 1
	while idx < 10000:
		var candidate: String = "%s_%02d" % [clean_prefix, idx]
		if not has_node(candidate):
			return candidate
		idx += 1
	return "%s_%d" % [clean_prefix, nodes.size() + 1]


func to_dict() -> Dictionary:
	var nodes_out: Array[Dictionary] = []
	for n: NodeDef in nodes:
		nodes_out.append(n.to_dict())

	var sorted_conns: Array[ConnectionDef] = connections.duplicate()
	sorted_conns.sort_custom(
		func(a: ConnectionDef, b: ConnectionDef) -> bool:
			return a.sort_key() < b.sort_key(),
	)
	var conns_out: Array[Dictionary] = []
	for c: ConnectionDef in sorted_conns:
		conns_out.append(c.to_dict())

	return { "id": id, "title": title, "nodes": nodes_out, "connections": conns_out }


static func from_dict(data: Dictionary) -> EpisodeDef:
	var ep: EpisodeDef = EpisodeDef.new()
	ep.id = EvaJsonUtil.get_str(data, "id", "episode_01")
	ep.title = EvaJsonUtil.get_str(data, "title", ep.id)
	var raw_nodes: Array[Dictionary] = EvaJsonUtil.get_dict_array(data, "nodes")
	for nd: Dictionary in raw_nodes:
		ep.nodes.append(NodeDef.from_dict(nd))
	var raw_conns: Array[Dictionary] = EvaJsonUtil.get_dict_array(data, "connections")
	for cd: Dictionary in raw_conns:
		ep.connections.append(ConnectionDef.from_dict(cd))
	return ep
