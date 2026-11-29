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

	if project.episodes.is_empty():
		issues.append(
			_issue(SEVERITY_ERROR, "", "", "NO_EPISODES", "В проекте нет ни одного эпизода.")
		)
		return issues

	for ep: EpisodeDef in project.episodes:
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


static func _validate_episode(
	project: StoryProject,
	ep: EpisodeDef,
	issues: Array[Dictionary],
) -> void:
	# 1. Duplicate node IDs and START count
	var seen_ids: Dictionary = { }
	var start_nodes: Array[NodeDef] = []
	for n: NodeDef in ep.nodes:
		if n.id.strip_edges().is_empty():
			issues.append(
				_issue(SEVERITY_ERROR, ep.id, n.id, "EMPTY_NODE_ID", "Узел имеет пустой ID.")
			)
		elif seen_ids.has(n.id):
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
			seen_ids[n.id] = true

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

	# 2. Dangling connections + adjacency map for BFS
	var adj: Dictionary[String, PackedStringArray] = { }
	for n: NodeDef in ep.nodes:
		adj[n.id] = PackedStringArray()

	for c: ConnectionDef in ep.connections:
		if not seen_ids.has(c.from_node) or not seen_ids.has(c.to_node):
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

	# 4. Per-node semantic, port, reference, and length checks
	for n: NodeDef in ep.nodes:
		_validate_node(project, ep, n, issues)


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
						"Реплика '%s' превышает %d знаков (%d)."
						% [n.id, SPEECH_CHAR_LIMIT, n.text_ru.length()],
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
			for i: int in range(n.choices.size()):
				var ch: Dictionary = n.choices[i]
				var txt_ru: String = EvaJsonUtil.get_str(ch, "text_ru", "")
				var cond: String = EvaJsonUtil.get_str(ch, "condition", "")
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
							"Узел CHOICE '%s', вариант #%d превышает %d знаков (%d)."
							% [n.id, i + 1, CHOICE_CHAR_LIMIT, txt_ru.length()],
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
			if not project.has_variable(n.var_id):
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
