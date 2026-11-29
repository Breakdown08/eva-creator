class_name EvaGraphLayout
extends RefCounted

const COLUMN_SPACING: float = 340.0
const ROW_SPACING: float = 230.0
const ORIGIN_X: float = 60.0
const ORIGIN_Y: float = 60.0


static func auto_layout_episode(ep: EpisodeDef) -> void:
	if ep == null or ep.nodes.is_empty():
		return

	var adj: Dictionary[String, PackedStringArray] = { }
	var parents: Dictionary[String, PackedStringArray] = { }
	for n: NodeDef in ep.nodes:
		adj[n.id] = PackedStringArray()
		parents[n.id] = PackedStringArray()

	var sorted_conns: Array[ConnectionDef] = ep.connections.duplicate()
	sorted_conns.sort_custom(
		func(a: ConnectionDef, b: ConnectionDef) -> bool:
			return a.sort_key() < b.sort_key(),
	)
	for c: ConnectionDef in sorted_conns:
		if adj.has(c.from_node) and adj.has(c.to_node):
			var outs: PackedStringArray = adj[c.from_node]
			if not outs.has(c.to_node):
				var _a1: bool = outs.append(c.to_node)
				adj[c.from_node] = outs
			var pars: PackedStringArray = parents[c.to_node]
			if not pars.has(c.from_node):
				var _a2: bool = pars.append(c.from_node)
				parents[c.to_node] = pars

	var starts: Array[NodeDef] = ep.get_start_nodes()
	var layer_map: Dictionary[String, int] = { }
	var active_stack: Dictionary[String, bool] = { }
	var visited_dfs: Dictionary[String, bool] = { }

	if not starts.is_empty():
		for st: NodeDef in starts:
			_assign_layers_dfs(st.id, 0, adj, layer_map, active_stack, visited_dfs)
	else:
		_assign_layers_dfs(ep.nodes[0].id, 0, adj, layer_map, active_stack, visited_dfs)

	var max_layer: int = 0
	for key_str: String in layer_map.keys():
		var lv: int = layer_map[key_str]
		if lv > max_layer:
			max_layer = lv

	var disconnected_layer: int = max_layer + 1
	for n: NodeDef in ep.nodes:
		if not layer_map.has(n.id):
			layer_map[n.id] = disconnected_layer

	var max_col: int = 0
	for n: NodeDef in ep.nodes:
		var col: int = layer_map[n.id]
		if col > max_col:
			max_col = col

	var node_row_index: Dictionary[String, float] = { }
	for col: int in range(max_col + 1):
		var typed_col: Array[NodeDef] = []
		for n: NodeDef in ep.nodes:
			if layer_map[n.id] == col:
				typed_col.append(n)
		if typed_col.is_empty():
			continue
		if col > 0:
			typed_col.sort_custom(
				func(a: NodeDef, b: NodeDef) -> bool:
					var pa: float = _parent_barycenter(a.id, parents, node_row_index)
					var pb: float = _parent_barycenter(b.id, parents, node_row_index)
					if not is_equal_approx(pa, pb):
						return pa < pb
					return a.id < b.id,
			)
		for row: int in range(typed_col.size()):
			var node_def: NodeDef = typed_col[row]
			node_row_index[node_def.id] = float(row)
			node_def.position = Vector2(
				ORIGIN_X + float(col) * COLUMN_SPACING,
				ORIGIN_Y + float(row) * ROW_SPACING,
			)


static func _assign_layers_dfs(
	node_id: String,
	depth: int,
	adj: Dictionary[String, PackedStringArray],
	layer_map: Dictionary[String, int],
	active_stack: Dictionary[String, bool],
	visited_dfs: Dictionary[String, bool],
) -> void:
	if active_stack.has(node_id):
		return
	var prev_depth: int = layer_map[node_id] if layer_map.has(node_id) else -1
	if prev_depth >= depth and visited_dfs.has(node_id):
		return
	layer_map[node_id] = depth
	visited_dfs[node_id] = true
	active_stack[node_id] = true
	if adj.has(node_id):
		var outs: PackedStringArray = adj[node_id]
		for target_id: String in outs:
			if not active_stack.has(target_id):
				_assign_layers_dfs(target_id, depth + 1, adj, layer_map, active_stack, visited_dfs)
	var _erased: bool = active_stack.erase(node_id)


static func _parent_barycenter(
	node_id: String,
	parents: Dictionary[String, PackedStringArray],
	node_row_index: Dictionary[String, float],
) -> float:
	if not parents.has(node_id):
		return 0.0
	var pars: PackedStringArray = parents[node_id]
	var sum: float = 0.0
	var count: int = 0
	for pid: String in pars:
		if node_row_index.has(pid):
			sum += node_row_index[pid]
			count += 1
	if count == 0:
		return 0.0
	return sum / float(count)
