class_name EvaGraphValidator
extends RefCounted

const SEVERITY_ERROR: String = "error"
const SEVERITY_WARNING: String = "warning"

const SPEECH_CHAR_LIMIT: int = 200
const CHOICE_CHAR_LIMIT: int = 60


static func validate_project(project: StoryProject) -> Array[Dictionary]:
	var issues: Array[Dictionary] = []
	if project == null:
		issues.append(_issue(SEVERITY_ERROR, "", "", "NULL_PROJECT", "Проект не загружен."))
		return issues

	_validate_registries(project, issues)

	if project.episodes.is_empty():
		issues.append(
			_issue(SEVERITY_ERROR, "", "", "NO_EPISODES", "В проекте нет ни одного эпизода.")
		)
		return issues

	var seen_ep_ids: Dictionary[String, bool] = { }
	for ep: EpisodeDef in project.episodes:
		if ep.id.strip_edges().is_empty():
			issues.append(
				_issue(SEVERITY_ERROR, ep.id, "", "EMPTY_EPISODE_ID", "Эпизод имеет пустой ID.")
			)
		elif not EpisodeDef.is_valid_id(ep.id):
			issues.append(
				_issue(
					SEVERITY_ERROR,
					ep.id,
					"",
					"INVALID_EPISODE_ID",
					"ID эпизода '%s' содержит недопустимые символы (допустимы A-Z, a-z, 0-9, _, -)."
					% ep.id,
				)
			)
		elif seen_ep_ids.has(ep.id):
			issues.append(
				_issue(
					SEVERITY_ERROR,
					ep.id,
					"",
					"DUPLICATE_EPISODE_ID",
					"Дублирующийся ID эпизода: '%s'." % ep.id,
				)
			)
		else:
			seen_ep_ids[ep.id] = true

		_validate_episode(project, ep, issues)

	return issues


static func count_by_severity(issues: Array[Dictionary], severity: String) -> int:
	var total: int = 0
	for item: Dictionary in issues:
		if EvaJsonUtil.get_str(item, "severity", "") == severity:
			total += 1
	return total


static func has_errors(issues: Array[Dictionary]) -> bool:
	return count_by_severity(issues, SEVERITY_ERROR) > 0


static func _validate_registries(project: StoryProject, issues: Array[Dictionary]) -> void:
	var seen_actors: Dictionary[String, bool] = { }
	for a: ActorDef in project.actors:
		if a.id.strip_edges().is_empty():
			issues.append(
				_issue(
					SEVERITY_ERROR,
					"",
					"",
					"EMPTY_ACTOR_ID",
					"В справочнике есть актор с пустым ID.",
				)
			)
		elif seen_actors.has(a.id):
			issues.append(
				_issue(
					SEVERITY_ERROR,
					"",
					"",
					"DUPLICATE_ACTOR_ID",
					"Дублирующийся ID актора: '%s'." % a.id,
				)
			)
		else:
			seen_actors[a.id] = true

	var seen_vars: Dictionary[String, bool] = { }
	for v: VarDef in project.variables:
		if v.id.strip_edges().is_empty():
			issues.append(
				_issue(
					SEVERITY_ERROR,
					"",
					"",
					"EMPTY_VARIABLE_ID",
					"В справочнике есть переменная с пустым ID.",
				)
			)
		elif seen_vars.has(v.id):
			issues.append(
				_issue(
					SEVERITY_ERROR,
					"",
					"",
					"DUPLICATE_VARIABLE_ID",
					"Дублирующийся ID переменной: '%s'." % v.id,
				)
			)
		else:
			seen_vars[v.id] = true

	var seen_cmds: Dictionary[String, bool] = { }
	for c: CommandDef in project.commands:
		if c.id.strip_edges().is_empty():
			issues.append(
				_issue(
					SEVERITY_ERROR,
					"",
					"",
					"EMPTY_COMMAND_ID",
					"В справочнике есть команда с пустым ID.",
				)
			)
		elif seen_cmds.has(c.id):
			issues.append(
				_issue(
					SEVERITY_ERROR,
					"",
					"",
					"DUPLICATE_COMMAND_ID",
					"Дублирующийся ID команды: '%s'." % c.id,
				)
			)
		else:
			seen_cmds[c.id] = true


static func _validate_episode(
	project: StoryProject,
	ep: EpisodeDef,
	issues: Array[Dictionary],
) -> void:
	# 1. Duplicate/invalid node IDs and START count
	var nodes_by_id: Dictionary[String, NodeDef] = { }
	var start_nodes: Array[NodeDef] = []
	for n: NodeDef in ep.nodes:
		if n.id.strip_edges().is_empty():
			issues.append(
				_issue(SEVERITY_ERROR, ep.id, n.id, "EMPTY_NODE_ID", "Узел имеет пустой ID.")
			)
		elif not EpisodeDef.is_valid_id(n.id):
			issues.append(
				_issue(
					SEVERITY_ERROR,
					ep.id,
					n.id,
					"INVALID_NODE_ID",
					"ID узла '%s' содержит недопустимые символы (допустимы A-Z, a-z, 0-9, _, -)."
					% n.id,
				)
			)
			if not nodes_by_id.has(n.id):
				nodes_by_id[n.id] = n
		elif nodes_by_id.has(n.id):
			issues.append(
				_issue(
					SEVERITY_ERROR,
					ep.id,
					n.id,
					"DUPLICATE_NODE_ID",
					"Дублирующийся ID узла: '%s'." % n.id,
				)
			)
		else:
			nodes_by_id[n.id] = n

		if n.node_type == NodeDef.TYPE_START:
			start_nodes.append(n)

	if start_nodes.is_empty():
		issues.append(
			_issue(
				SEVERITY_ERROR,
				ep.id,
				"",
				"MISSING_START",
				"В эпизоде '%s' отсутствует узел START." % ep.id,
			)
		)
	elif start_nodes.size() > 1:
		for i: int in range(1, start_nodes.size()):
			var extra: NodeDef = start_nodes[i]
			issues.append(
				_issue(
					SEVERITY_ERROR,
					ep.id,
					extra.id,
					"MULTIPLE_START",
					"В эпизоде '%s' более одного узла START (лишний: '%s')." % [ep.id, extra.id],
				)
			)

	# 2. Connection validity + adjacency map for BFS & instant-loop detection
	var adj: Dictionary[String, PackedStringArray] = { }
	for n: NodeDef in ep.nodes:
		adj[n.id] = PackedStringArray()

	for c: ConnectionDef in ep.connections:
		if not nodes_by_id.has(c.from_node) or not nodes_by_id.has(c.to_node):
			issues.append(
				_issue(
					SEVERITY_ERROR,
					ep.id,
					c.from_node,
					"DANGLING_CONNECTION",
					"Связь '%s' -> '%s' указывает на несуществующий узел."
					% [c.from_node, c.to_node],
				)
			)
			continue

		var from_nd: NodeDef = nodes_by_id[c.from_node]
		var to_nd: NodeDef = nodes_by_id[c.to_node]
		if to_nd.node_type == NodeDef.TYPE_START:
			issues.append(
				_issue(
					SEVERITY_ERROR,
					ep.id,
					c.to_node,
					"CONNECTION_TO_START",
					"Связь '%s' -> '%s' не может входить в узел START." % [c.from_node, c.to_node],
				)
			)
		if c.from_port < 0 or c.from_port >= from_nd.get_output_port_count() or c.to_port != 0:
			issues.append(
				_issue(
					SEVERITY_ERROR,
					ep.id,
					c.from_node,
					"INVALID_CONNECTION_PORT",
					"Связь '%s':%d -> '%s':%d использует несуществующий порт."
					% [c.from_node, c.from_port, c.to_node, c.to_port],
				)
			)
			continue

		var outs: PackedStringArray = adj[c.from_node]
		if not outs.has(c.to_node):
			var _a: bool = outs.append(c.to_node)
			adj[c.from_node] = outs

	# 3. Unreachable nodes (BFS from START)
	if not start_nodes.is_empty():
		var visited: Dictionary[String, bool] = { }
		var queue: Array[String] = []
		for st: NodeDef in start_nodes:
			visited[st.id] = true
			queue.append(st.id)

		var head: int = 0
		while head < queue.size():
			var cur_id: String = queue[head]
			head += 1
			if adj.has(cur_id):
				var neighbors: PackedStringArray = adj[cur_id]
				for nxt: String in neighbors:
					if not visited.has(nxt):
						visited[nxt] = true
						queue.append(nxt)

		for n: NodeDef in ep.nodes:
			if not visited.has(n.id):
				issues.append(
					_issue(
						SEVERITY_ERROR,
						ep.id,
						n.id,
						"UNREACHABLE_NODE",
						"Узел '%s' недостижим от START." % n.id,
					)
				)

	# 4. Instant-step infinite loop detection (cycles containing only non-pausing nodes)
	_detect_instant_loops(ep, nodes_by_id, adj, issues)

	# 5. Per-node semantic, port, reference, and length checks
	for n: NodeDef in ep.nodes:
		_validate_node(project, ep, n, issues)


static func _is_non_pausing_node(n: NodeDef) -> bool:
	match n.node_type:
		NodeDef.TYPE_START, NodeDef.TYPE_BRANCH, NodeDef.TYPE_SET_VAR:
			return true
		NodeDef.TYPE_COMMAND:
			return not n.wait_for_result
		_:
			return false


static func _detect_instant_loops(
	ep: EpisodeDef,
	nodes_by_id: Dictionary[String, NodeDef],
	adj: Dictionary[String, PackedStringArray],
	issues: Array[Dictionary],
) -> void:
	# 0 = unvisited, 1 = on recursion stack, 2 = done
	var color: Dictionary[String, int] = { }
	var reported: Dictionary[String, bool] = { }

	for n: NodeDef in ep.nodes:
		if not _is_non_pausing_node(n):
			continue
		var st: int = color[n.id] if color.has(n.id) else 0
		if st == 0:
			_dfs_instant_loop(ep.id, n.id, nodes_by_id, adj, color, reported, issues)


static func _dfs_instant_loop(
	episode_id: String,
	node_id: String,
	nodes_by_id: Dictionary[String, NodeDef],
	adj: Dictionary[String, PackedStringArray],
	color: Dictionary[String, int],
	reported: Dictionary[String, bool],
	issues: Array[Dictionary],
) -> void:
	color[node_id] = 1
	if adj.has(node_id):
		var outs: PackedStringArray = adj[node_id]
		for nxt: String in outs:
			if not nodes_by_id.has(nxt):
				continue
			var nxt_nd: NodeDef = nodes_by_id[nxt]
			if not _is_non_pausing_node(nxt_nd):
				continue
			var nxt_color: int = color[nxt] if color.has(nxt) else 0
			if nxt_color == 1:
				if not reported.has(node_id):
					reported[node_id] = true
					issues.append(
						_issue(
							SEVERITY_ERROR,
							episode_id,
							node_id,
							"INSTANT_LOOP",
							"Обнаружен мгновенный бесконечный цикл без паузы через '%s' -> '%s'."
							% [node_id, nxt],
						)
					)
			elif nxt_color == 0:
				_dfs_instant_loop(episode_id, nxt, nodes_by_id, adj, color, reported, issues)
	color[node_id] = 2


static func _validate_node(
	project: StoryProject,
	ep: EpisodeDef,
	n: NodeDef,
	issues: Array[Dictionary],
) -> void:
	match n.node_type:
		NodeDef.TYPE_START:
			if ep.get_first_outgoing_target(n.id, 0).is_empty():
				issues.append(
					_issue(
						SEVERITY_ERROR,
						ep.id,
						n.id,
						"DEAD_END",
						"Узел START '%s' не имеет исходящей связи." % n.id,
					)
				)
		NodeDef.TYPE_SPEECH:
			if ep.get_first_outgoing_target(n.id, 0).is_empty():
				issues.append(
					_issue(
						SEVERITY_ERROR,
						ep.id,
						n.id,
						"DEAD_END",
						"Узел SPEECH '%s' — тупик (нет исходящей связи)." % n.id,
					)
				)
			if n.text_ru.strip_edges().is_empty():
				issues.append(
					_issue(
						SEVERITY_ERROR,
						ep.id,
						n.id,
						"EMPTY_SPEECH_TEXT",
						"Узел SPEECH '%s' имеет пустой text_ru." % n.id,
					)
				)
			elif n.text_ru.length() > SPEECH_CHAR_LIMIT:
				issues.append(
					_issue(
						SEVERITY_WARNING,
						ep.id,
						n.id,
						"SPEECH_TOO_LONG",
						"Реплика '%s' (RU) превышает %d знаков (%d)."
						% [n.id, SPEECH_CHAR_LIMIT, n.text_ru.length()],
					)
				)
			if n.text_en.length() > SPEECH_CHAR_LIMIT:
				issues.append(
					_issue(
						SEVERITY_WARNING,
						ep.id,
						n.id,
						"SPEECH_TOO_LONG",
						"Реплика '%s' (EN) превышает %d знаков (%d)."
						% [n.id, SPEECH_CHAR_LIMIT, n.text_en.length()],
					)
				)
			var actor: ActorDef = project.get_actor(n.actor_id)
			if actor == null:
				issues.append(
					_issue(
						SEVERITY_ERROR,
						ep.id,
						n.id,
						"UNKNOWN_ACTOR",
						"Узел '%s' ссылается на несуществующего актора '%s'." % [n.id, n.actor_id],
					)
				)
			elif not n.emotion.is_empty() and not actor.has_emotion(n.emotion):
				issues.append(
					_issue(
						SEVERITY_ERROR,
						ep.id,
						n.id,
						"UNKNOWN_EMOTION",
						"Узел '%s': эмоция '%s' отсутствует у актора '%s'."
						% [n.id, n.emotion, n.actor_id],
					)
				)
		NodeDef.TYPE_CHOICE:
			if n.choices.is_empty():
				issues.append(
					_issue(
						SEVERITY_ERROR,
						ep.id,
						n.id,
						"EMPTY_CHOICES",
						"Узел CHOICE '%s' не содержит вариантов ответа." % n.id,
					)
				)
			var seen_choice_ids: Dictionary[String, bool] = { }
			var has_unconditional_option: bool = false
			for i: int in range(n.choices.size()):
				var ch: Dictionary = n.choices[i]
				var raw_oid: String = EvaJsonUtil.get_str(ch, "id", "").strip_edges()
				var eff_oid: String = raw_oid if not raw_oid.is_empty() else ("opt_%d" % i)
				if seen_choice_ids.has(eff_oid):
					issues.append(
						_issue(
							SEVERITY_ERROR,
							ep.id,
							n.id,
							"DUPLICATE_CHOICE_ID",
							"Узел CHOICE '%s': дублирующийся ID варианта '%s'." % [n.id, eff_oid],
						)
					)
				else:
					seen_choice_ids[eff_oid] = true

				var txt_ru: String = EvaJsonUtil.get_str(ch, "text_ru", "")
				var txt_en: String = EvaJsonUtil.get_str(ch, "text_en", "")
				var cond: String = EvaJsonUtil.get_str(ch, "condition", "")
				if cond.strip_edges().is_empty():
					has_unconditional_option = true
				if txt_ru.strip_edges().is_empty():
					issues.append(
						_issue(
							SEVERITY_ERROR,
							ep.id,
							n.id,
							"EMPTY_CHOICE_TEXT",
							"Узел CHOICE '%s', вариант #%d: пустой text_ru." % [n.id, i + 1],
						)
					)
				elif txt_ru.length() > CHOICE_CHAR_LIMIT:
					issues.append(
						_issue(
							SEVERITY_WARNING,
							ep.id,
							n.id,
							"CHOICE_TOO_LONG",
							"Узел CHOICE '%s', вариант #%d (RU) превышает %d знаков (%d)."
							% [n.id, i + 1, CHOICE_CHAR_LIMIT, txt_ru.length()],
						)
					)
				if txt_en.length() > CHOICE_CHAR_LIMIT:
					issues.append(
						_issue(
							SEVERITY_WARNING,
							ep.id,
							n.id,
							"CHOICE_TOO_LONG",
							"Узел CHOICE '%s', вариант #%d (EN) превышает %d знаков (%d)."
							% [n.id, i + 1, CHOICE_CHAR_LIMIT, txt_en.length()],
						)
					)
				if not cond.strip_edges().is_empty():
					_validate_condition(project, ep.id, n.id, cond, issues)
				if ep.get_first_outgoing_target(n.id, i).is_empty():
					issues.append(
						_issue(
							SEVERITY_ERROR,
							ep.id,
							n.id,
							"UNCONNECTED_PORT",
							"Узел CHOICE '%s': выходной порт #%d не подключён." % [n.id, i + 1],
						)
					)
			if not n.choices.is_empty() and not has_unconditional_option:
				issues.append(
					_issue(
						SEVERITY_WARNING,
						ep.id,
						n.id,
						"NO_UNCONDITIONAL_CHOICE",
						"Узел CHOICE '%s': у всех вариантов заданы условия — при их ложности не останется доступных вариантов."
						% n.id,
					)
				)
		NodeDef.TYPE_BRANCH:
			for i: int in range(n.branches.size()):
				var br: Dictionary = n.branches[i]
				var cond: String = EvaJsonUtil.get_str(br, "condition", "")
				if cond.strip_edges().is_empty():
					issues.append(
						_issue(
							SEVERITY_ERROR,
							ep.id,
							n.id,
							"EMPTY_BRANCH_CONDITION",
							"Узел BRANCH '%s': ветка #%d имеет пустое условие." % [n.id, i + 1],
						)
					)
				else:
					_validate_condition(project, ep.id, n.id, cond, issues)
				if ep.get_first_outgoing_target(n.id, i).is_empty():
					issues.append(
						_issue(
							SEVERITY_ERROR,
							ep.id,
							n.id,
							"UNCONNECTED_PORT",
							"Узел BRANCH '%s': порт ветки #%d не подключён." % [n.id, i + 1],
						)
					)
			var else_port: int = n.branches.size()
			if ep.get_first_outgoing_target(n.id, else_port).is_empty():
				issues.append(
					_issue(
						SEVERITY_ERROR,
						ep.id,
						n.id,
						"UNCONNECTED_PORT",
						"Узел BRANCH '%s': порт 'else' не подключён." % n.id,
					)
				)
		NodeDef.TYPE_SET_VAR:
			if ep.get_first_outgoing_target(n.id, 0).is_empty():
				issues.append(
					_issue(
						SEVERITY_ERROR,
						ep.id,
						n.id,
						"DEAD_END",
						"Узел SET_VAR '%s' — тупик (нет исходящей связи)." % n.id,
					)
				)
			var vdef: VarDef = project.get_variable(n.var_id)
			if vdef == null:
				issues.append(
					_issue(
						SEVERITY_ERROR,
						ep.id,
						n.id,
						"UNKNOWN_VARIABLE",
						"Узел SET_VAR '%s' ссылается на несуществующую переменную '%s'."
						% [n.id, n.var_id],
					)
				)
			if not NodeDef.VALID_OPS.has(n.op):
				issues.append(
					_issue(
						SEVERITY_ERROR,
						ep.id,
						n.id,
						"INVALID_OP",
						"Узел SET_VAR '%s' использует недопустимый оператор '%s'." % [n.id, n.op],
					)
				)
			elif vdef != null:
				if (
					(vdef.var_type == VarDef.TYPE_BOOL and n.op != "=")
					or (vdef.var_type == VarDef.TYPE_STRING and n.op == "-=")
				):
					issues.append(
						_issue(
							SEVERITY_WARNING,
							ep.id,
							n.id,
							"INCOMPATIBLE_OP",
							"Узел SET_VAR '%s': оператор '%s' несовместим с типом '%s' переменной '%s'."
							% [n.id, n.op, vdef.var_type, vdef.id],
						)
					)
		NodeDef.TYPE_COMMAND:
			if ep.get_first_outgoing_target(n.id, 0).is_empty():
				issues.append(
					_issue(
						SEVERITY_ERROR,
						ep.id,
						n.id,
						"DEAD_END",
						"Узел COMMAND '%s' — тупик (нет исходящей связи)." % n.id,
					)
				)
			if not project.has_command(n.command_id):
				issues.append(
					_issue(
						SEVERITY_ERROR,
						ep.id,
						n.id,
						"UNKNOWN_COMMAND",
						"Узел COMMAND '%s' ссылается на несуществующую команду '%s'."
						% [n.id, n.command_id],
					)
				)
			if not EvaJsonUtil.is_valid_json_object(n.payload_json):
				issues.append(
					_issue(
						SEVERITY_ERROR,
						ep.id,
						n.id,
						"INVALID_PAYLOAD_JSON",
						"Узел COMMAND '%s': некорректный JSON в payload_json." % n.id,
					)
				)
		NodeDef.TYPE_END:
			if not n.next_episode_id.is_empty() and not project.has_episode(n.next_episode_id):
				issues.append(
					_issue(
						SEVERITY_ERROR,
						ep.id,
						n.id,
						"UNKNOWN_NEXT_EPISODE",
						"Узел END '%s' ссылается на несуществующий эпизод '%s'."
						% [n.id, n.next_episode_id],
					)
				)
		_:
			pass


static func _validate_condition(
	project: StoryProject,
	episode_id: String,
	node_id: String,
	cond: String,
	issues: Array[Dictionary],
) -> void:
	var parsed: Dictionary = EvaConditionEval.parse_condition(cond)
	if not EvaJsonUtil.get_bool(parsed, "valid", false):
		issues.append(
			_issue(
				SEVERITY_ERROR,
				episode_id,
				node_id,
				"INVALID_CONDITION",
				"Узел '%s': некорректный синтаксис условия '%s'." % [node_id, cond],
			)
		)
		return
	var var_id: String = EvaJsonUtil.get_str(parsed, "var_id", "")
	if not var_id.is_empty() and not project.has_variable(var_id):
		issues.append(
			_issue(
				SEVERITY_ERROR,
				episode_id,
				node_id,
				"UNKNOWN_VARIABLE",
				"Узел '%s': условие ссылается на несуществующую переменную '%s'."
				% [node_id, var_id],
			)
		)


static func _issue(
	severity: String,
	episode_id: String,
	node_id: String,
	code: String,
	message: String,
) -> Dictionary:
	return {
		"severity": severity,
		"episode_id": episode_id,
		"node_id": node_id,
		"code": code,
		"message": message,
	}
