class_name CsvEpisodeImporter
extends RefCounted

const ACTOR_PALETTE: PackedStringArray = [
	"#6e8898",
	"#7aa2c4",
	"#c99a6b",
	"#a882b5",
	"#6ea88f",
	"#c27d7d",
]


static func import_from_file(
	csv_path: String,
	project_name: String = "Imported Story",
	episode_id: String = "episode_01",
	episode_title: String = "Эпизод 1",
) -> StoryProject:
	if not FileAccess.file_exists(csv_path):
		return null
	var file: FileAccess = FileAccess.open(csv_path, FileAccess.READ)
	if file == null:
		return null
	var text: String = file.get_as_text()
	file.close()
	return import_from_csv_text(text, project_name, episode_id, episode_title)


static func import_from_csv_text(
	csv_text: String,
	project_name: String = "Imported Story",
	episode_id: String = "episode_01",
	episode_title: String = "Эпизод 1",
) -> StoryProject:
	var raw_rows: Array[PackedStringArray] = EvaCsvUtil.parse_csv(csv_text)
	if raw_rows.size() < 2:
		return null

	var header: PackedStringArray = raw_rows[0]
	var col_idx: Dictionary = { }
	for i: int in range(header.size()):
		col_idx[header[i].strip_edges().to_lower()] = i

	var rows: Array[Dictionary] = []
	for r: int in range(1, raw_rows.size()):
		var fields: PackedStringArray = raw_rows[r]
		var row_id: String = _field(fields, col_idx, "id")
		if row_id.is_empty():
			continue
		rows.append(
			{
				"id": row_id,
				"scene": _field(fields, col_idx, "scene"),
				"speaker": _field(fields, col_idx, "speaker"),
				"emotion": _field(fields, col_idx, "emotion"),
				"condition": _field(fields, col_idx, "condition"),
				"ru": _field(fields, col_idx, "ru"),
				"en": _field(fields, col_idx, "en"),
				"notes": _field(fields, col_idx, "notes"),
			}
		)

	if rows.is_empty():
		return null

	var proj: StoryProject = StoryProject.new()
	proj.project_name = project_name

	_populate_actors(proj, rows)
	_populate_variables(proj, rows)
	_populate_explicit_commands(proj, rows)

	var ep: EpisodeDef = EpisodeDef.create(episode_id, episode_title)
	proj.episodes.append(ep)
	_build_episode_graph(proj, ep, rows)
	EvaGraphLayout.auto_layout_episode(ep)
	return proj


static func _field(fields: PackedStringArray, col_idx: Dictionary, col_name: String) -> String:
	if not col_idx.has(col_name):
		return ""
	var idx: int = EvaJsonUtil.get_int(col_idx, col_name, -1)
	if idx < 0 or idx >= fields.size():
		return ""
	return fields[idx].strip_edges()


static func _populate_actors(proj: StoryProject, rows: Array[Dictionary]) -> void:
	var actor_order: Array[String] = []
	var actor_emotions: Dictionary[String, PackedStringArray] = { }

	for row: Dictionary in rows:
		var spk: String = EvaJsonUtil.get_str(row, "speaker", "")
		if spk.is_empty() or spk == "choice" or spk == "command":
			continue
		if not actor_emotions.has(spk):
			actor_order.append(spk)
			actor_emotions[spk] = PackedStringArray()
		var emo: String = EvaJsonUtil.get_str(row, "emotion", "")
		if not emo.is_empty():
			var emos: PackedStringArray = actor_emotions[spk]
			if not emos.has(emo):
				var _a: bool = emos.append(emo)
				actor_emotions[spk] = emos

	for idx: int in range(actor_order.size()):
		var actor_id: String = actor_order[idx]
		var display_name: String = _default_actor_display_name(actor_id)
		var color: String = ACTOR_PALETTE[idx % ACTOR_PALETTE.size()]
		var emos_typed: Array[String] = []
		var raw_emos: PackedStringArray = actor_emotions[actor_id]
		for emo_s: String in raw_emos:
			emos_typed.append(emo_s)
		proj.actors.append(ActorDef.create(actor_id, display_name, emos_typed, color))


static func _default_actor_display_name(actor_id: String) -> String:
	match actor_id:
		"narrator":
			return "Рассказчик"
		"keeper":
			return "Смотритель"
		"guest":
			return "Гость"
		"journal":
			return "Судовой журнал"
		_:
			return actor_id.replace("_", " ").capitalize()


static func _populate_variables(proj: StoryProject, rows: Array[Dictionary]) -> void:
	var seen: Dictionary[String, bool] = { }

	for row: Dictionary in rows:
		var cond: String = EvaJsonUtil.get_str(row, "condition", "")
		if not cond.is_empty():
			var parsed: Dictionary = EvaConditionEval.parse_condition(cond)
			if EvaJsonUtil.get_bool(parsed, "valid", false):
				var vid: String = EvaJsonUtil.get_str(parsed, "var_id", "")
				var op: String = EvaJsonUtil.get_str(parsed, "op", "")
				var rhs: String = EvaJsonUtil.get_str(parsed, "rhs", "")
				if not vid.is_empty() and not seen.has(vid):
					seen[vid] = true
					var vtype: String = VarDef.TYPE_STRING
					var def_val: String = ""
					if op == ">=" or op == "<=" or op == ">" or op == "<" or rhs.is_valid_int():
						vtype = VarDef.TYPE_INT
						def_val = "0"
					elif rhs == "true" or rhs == "false":
						vtype = VarDef.TYPE_BOOL
						def_val = "false"
					proj.variables.append(VarDef.create(vid, vtype, def_val))

		var spk: String = EvaJsonUtil.get_str(row, "speaker", "")
		if spk == "choice":
			var assign: Dictionary = _extract_assignment_from_notes(
				EvaJsonUtil.get_str(row, "notes", "")
			)
			var vid: String = EvaJsonUtil.get_str(assign, "var_id", "")
			var rhs: String = EvaJsonUtil.get_str(assign, "value", "")
			if not vid.is_empty() and not seen.has(vid):
				seen[vid] = true
				var low_rhs: String = rhs.strip_edges().to_lower()
				var vtype: String = VarDef.TYPE_STRING
				var def_val: String = ""
				if low_rhs == "true" or low_rhs == "false":
					vtype = VarDef.TYPE_BOOL
					def_val = "false"
				elif rhs.is_valid_int():
					vtype = VarDef.TYPE_INT
					def_val = "0"
				proj.variables.append(VarDef.create(vid, vtype, def_val))


static func _populate_explicit_commands(proj: StoryProject, rows: Array[Dictionary]) -> void:
	for row: Dictionary in rows:
		if EvaJsonUtil.get_str(row, "speaker", "") != "command":
			continue
		var cmd_id: String = EvaJsonUtil.get_str(row, "emotion", "")
		if cmd_id.is_empty():
			cmd_id = EvaJsonUtil.get_str(row, "id", "command")
		if proj.has_command(cmd_id):
			continue
		var desc: String = EvaJsonUtil.get_str(row, "ru", cmd_id)
		var mocks: Array[Dictionary] = _parse_mock_specs(
			EvaJsonUtil.get_str(row, "notes", ""),
			proj,
		)
		proj.commands.append(CommandDef.create(cmd_id, desc, mocks))


static func _parse_mock_specs(spec: String, proj: StoryProject) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var trimmed: String = spec.strip_edges()
	if trimmed.is_empty():
		return result
	for raw_part: String in trimmed.split("|"):
		var part: String = raw_part.strip_edges()
		if part.is_empty():
			continue
		var colon_idx: int = part.find(":")
		if colon_idx < 0:
			result.append({ "label": part, "vars": { } })
			continue
		var label: String = part.substr(0, colon_idx).strip_edges()
		var assign_str: String = part.substr(colon_idx + 1).strip_edges()
		var vars_dict: Dictionary = { }
		if not assign_str.is_empty():
			var eq_idx: int = assign_str.find("=")
			if eq_idx > 0:
				var vid: String = assign_str.substr(0, eq_idx).strip_edges()
				var val_s: String = assign_str.substr(eq_idx + 1).strip_edges()
				var vdef: VarDef = proj.get_variable(vid)
				if vdef != null and vdef.var_type == VarDef.TYPE_INT and val_s.is_valid_int():
					vars_dict[vid] = val_s.to_int()
				elif vdef != null and vdef.var_type == VarDef.TYPE_BOOL:
					vars_dict[vid] = val_s.to_lower() == "true" or val_s == "1"
				else:
					vars_dict[vid] = val_s
		result.append({ "label": label, "vars": vars_dict })
	return result


static func _build_episode_graph(
	proj: StoryProject,
	ep: EpisodeDef,
	rows: Array[Dictionary],
) -> void:
	var n_start: NodeDef = NodeDef.create("start", NodeDef.TYPE_START)
	ep.nodes.append(n_start)

	var frontier: Array[Dictionary] = [{ "node_id": "start", "port": 0 }]
	var known_set_vars: Dictionary[String, bool] = { }
	var last_command_node_id: String = ""

	var i: int = 0
	var total: int = rows.size()
	while i < total:
		var row: Dictionary = rows[i]
		var speaker: String = EvaJsonUtil.get_str(row, "speaker", "")
		var cond: String = EvaJsonUtil.get_str(row, "condition", "")
		var scene_name: String = EvaJsonUtil.get_str(row, "scene", "")

		# 1. Explicit COMMAND row
		if speaker == "command":
			var cmd_id: String = EvaJsonUtil.get_str(row, "emotion", "")
			if cmd_id.is_empty():
				cmd_id = EvaJsonUtil.get_str(row, "id", "command")
			var node_id: String = EvaJsonUtil.get_str(row, "id", "cmd_%s" % cmd_id)
			if ep.has_node(node_id):
				node_id = ep.generate_node_id(node_id)
			var cmd_node: NodeDef = NodeDef.create(node_id, NodeDef.TYPE_COMMAND)
			cmd_node.command_id = cmd_id
			var raw_payload: String = EvaJsonUtil.get_str(row, "en", "{}")
			cmd_node.payload_json = (
				raw_payload if EvaJsonUtil.is_valid_json_object(raw_payload) else "{}"
			)
			cmd_node.wait_for_result = true
			ep.nodes.append(cmd_node)
			_connect_frontier(ep, frontier, node_id)
			frontier = [{ "node_id": node_id, "port": 0 }]
			last_command_node_id = node_id

			# Mark any vars produced by this command's mocks as populated
			var cdef: CommandDef = proj.get_command(cmd_id)
			if cdef != null:
				for m: Dictionary in cdef.mock_outputs:
					var mv: Dictionary = EvaJsonUtil.get_dict(m, "vars")
					for k: String in mv.keys():
						known_set_vars[k] = true
			i += 1
			continue

		# 2. Consecutive CHOICE rows -> single CHOICE node + SET_VAR + paired reactions
		if speaker == "choice":
			var choice_rows: Array[Dictionary] = []
			while i < total and EvaJsonUtil.get_str(rows[i], "speaker", "") == "choice":
				choice_rows.append(rows[i])
				i += 1

			var choice_var: String = ""
			if not choice_rows.is_empty():
				var first_assign: Dictionary = _extract_assignment_from_notes(
					EvaJsonUtil.get_str(choice_rows[0], "notes", "")
				)
				choice_var = EvaJsonUtil.get_str(first_assign, "var_id", "")

			var react_rows: Array[Dictionary] = []
			var j: int = i
			while j < total and not EvaJsonUtil.get_str(rows[j], "condition", "").is_empty():
				var rcond: String = EvaJsonUtil.get_str(rows[j], "condition", "")
				var rvar: String = EvaJsonUtil.get_str(
					EvaConditionEval.parse_condition(rcond),
					"var_id",
					"",
				)
				if not choice_var.is_empty() and rvar != choice_var:
					break
				react_rows.append(rows[j])
				j += 1

			var choice_node_id: String = ep.generate_node_id(
				scene_name if not scene_name.is_empty() else "choice"
			)
			var choice_node: NodeDef = NodeDef.create(choice_node_id, NodeDef.TYPE_CHOICE)
			for c_idx: int in range(choice_rows.size()):
				var crow: Dictionary = choice_rows[c_idx]
				choice_node.choices.append(
					{
						"id": EvaJsonUtil.get_str(crow, "id", "opt_%d" % c_idx),
						"text_ru": EvaJsonUtil.get_str(crow, "ru", ""),
						"text_en": EvaJsonUtil.get_str(crow, "en", ""),
						"condition": EvaJsonUtil.get_str(crow, "condition", ""),
					}
				)
			ep.nodes.append(choice_node)
			_connect_frontier(ep, frontier, choice_node_id)

			var next_frontier: Array[Dictionary] = []
			var matched_reactions: Array[Dictionary] = _match_choice_reactions(
				choice_rows,
				react_rows,
			)
			var paired_reactions: bool = matched_reactions.size() == choice_rows.size()
			if paired_reactions:
				i = j

			for c_idx: int in range(choice_rows.size()):
				var crow: Dictionary = choice_rows[c_idx]
				var assign: Dictionary = _extract_assignment_from_notes(
					EvaJsonUtil.get_str(crow, "notes", "")
				)
				var tail_id: String = choice_node_id
				var tail_port: int = c_idx

				if not assign.is_empty():
					var var_id: String = EvaJsonUtil.get_str(assign, "var_id", "")
					var val_str: String = EvaJsonUtil.get_str(assign, "value", "")
					known_set_vars[var_id] = true
					var set_id: String = ep.generate_node_id("set_%s_%s" % [var_id, val_str])
					var set_node: NodeDef = NodeDef.create(set_id, NodeDef.TYPE_SET_VAR)
					set_node.var_id = var_id
					set_node.op = "="
					set_node.value = val_str
					ep.nodes.append(set_node)
					var _c_set: bool = ep.add_connection(tail_id, tail_port, set_id, 0)
					tail_id = set_id
					tail_port = 0

				if paired_reactions:
					var rrow: Dictionary = matched_reactions[c_idx]
					var sp_node: NodeDef = _make_speech_node(ep, rrow)
					ep.nodes.append(sp_node)
					var _c_sp: bool = ep.add_connection(tail_id, tail_port, sp_node.id, 0)
					tail_id = sp_node.id
					tail_port = 0

				next_frontier.append({ "node_id": tail_id, "port": tail_port })

			frontier = next_frontier
			last_command_node_id = ""
			continue

		# 3. Consecutive conditional rows sharing the same LHS variable -> BRANCH
		if not cond.is_empty():
			var first_parsed: Dictionary = EvaConditionEval.parse_condition(cond)
			var first_var: String = EvaJsonUtil.get_str(first_parsed, "var_id", "")
			var first_op: String = EvaJsonUtil.get_str(first_parsed, "op", "")
			var group_rows: Array[Dictionary] = [row]
			var k: int = i + 1
			while k < total:
				var next_cond: String = EvaJsonUtil.get_str(rows[k], "condition", "")
				if next_cond.is_empty():
					break
				var next_var: String = EvaJsonUtil.get_str(
					EvaConditionEval.parse_condition(next_cond),
					"var_id",
					"",
				)
				if next_var != first_var:
					break
				group_rows.append(rows[k])
				k += 1

			# Case 3A: Progressive numeric threshold loop (e.g. var >= 50 then var >= 92)
			if group_rows.size() == 2 and (first_op == ">=" or first_op == ">"):
				var mid_row: Dictionary = group_rows[0]
				var done_row: Dictionary = group_rows[1]
				var mid_cond: String = EvaJsonUtil.get_str(mid_row, "condition", "")
				var done_cond: String = EvaJsonUtil.get_str(done_row, "condition", "")

				var loop_cmd_id: String = last_command_node_id
				if loop_cmd_id.is_empty():
					loop_cmd_id = _insert_implicit_threshold_command(
						proj,
						ep,
						frontier,
						first_var,
						mid_cond,
						done_cond,
					)
					frontier = [{ "node_id": loop_cmd_id, "port": 0 }]
					known_set_vars[first_var] = true

				var br_id: String = ep.generate_node_id("branch_%s" % first_var)
				var br_node: NodeDef = NodeDef.create(br_id, NodeDef.TYPE_BRANCH)
				br_node.branches.append({ "condition": done_cond, "label": done_cond })
				br_node.branches.append({ "condition": mid_cond, "label": mid_cond })
				ep.nodes.append(br_node)
				_connect_frontier(ep, frontier, br_id)

				var done_sp: NodeDef = _make_speech_node(ep, done_row)
				var mid_sp: NodeDef = _make_speech_node(ep, mid_row)
				ep.nodes.append(done_sp)
				ep.nodes.append(mid_sp)

				var _cd: bool = ep.add_connection(br_id, 0, done_sp.id, 0)
				var _cm: bool = ep.add_connection(br_id, 1, mid_sp.id, 0)
				var _cl: bool = ep.add_connection(mid_sp.id, 0, loop_cmd_id, 0)
				var _ce: bool = ep.add_connection(br_id, 2, loop_cmd_id, 0)

				frontier = [{ "node_id": done_sp.id, "port": 0 }]
				last_command_node_id = ""
				i = k
				continue

			# Case 3B: Standard multi-way branch (insert implicit command if var was never set)
			if not known_set_vars.has(first_var) and not first_var.is_empty():
				var cmd_node_id: String = _insert_implicit_select_command(
					proj,
					ep,
					frontier,
					first_var,
					group_rows,
				)
				frontier = [{ "node_id": cmd_node_id, "port": 0 }]
				known_set_vars[first_var] = true

			var br_id: String = ep.generate_node_id("branch_%s_%s" % [scene_name, first_var])
			var br_node: NodeDef = NodeDef.create(br_id, NodeDef.TYPE_BRANCH)
			var next_frontier: Array[Dictionary] = []
			var last_speech_id: String = ""

			for b_idx: int in range(group_rows.size()):
				var grow: Dictionary = group_rows[b_idx]
				var gcond: String = EvaJsonUtil.get_str(grow, "condition", "")
				var parsed_g: Dictionary = EvaConditionEval.parse_condition(gcond)
				var rhs_lbl: String = EvaJsonUtil.get_str(parsed_g, "rhs", gcond)
				br_node.branches.append({ "condition": gcond, "label": rhs_lbl })

			ep.nodes.append(br_node)
			_connect_frontier(ep, frontier, br_id)

			for b_idx: int in range(group_rows.size()):
				var grow: Dictionary = group_rows[b_idx]
				var sp: NodeDef = _make_speech_node(ep, grow)
				ep.nodes.append(sp)
				var _cb: bool = ep.add_connection(br_id, b_idx, sp.id, 0)
				last_speech_id = sp.id
				next_frontier.append({ "node_id": sp.id, "port": 0 })

			if not last_speech_id.is_empty():
				var _celse: bool = ep.add_connection(br_id, group_rows.size(), last_speech_id, 0)

			frontier = next_frontier
			last_command_node_id = ""
			i = k
			continue

		# 4. Regular unconditional SPEECH row
		var speech_node: NodeDef = _make_speech_node(ep, row)
		ep.nodes.append(speech_node)
		_connect_frontier(ep, frontier, speech_node.id)
		frontier = [{ "node_id": speech_node.id, "port": 0 }]
		last_command_node_id = ""
		i += 1

	var end_node: NodeDef = NodeDef.create(ep.generate_node_id("end_episode"), NodeDef.TYPE_END)
	ep.nodes.append(end_node)
	_connect_frontier(ep, frontier, end_node.id)


static func _insert_implicit_select_command(
	proj: StoryProject,
	ep: EpisodeDef,
	frontier: Array[Dictionary],
	var_id: String,
	group_rows: Array[Dictionary],
) -> String:
	var cmd_id: String = "select_%s" % var_id
	if not proj.has_command(cmd_id):
		var mocks: Array[Dictionary] = []
		for grow: Dictionary in group_rows:
			var gcond: String = EvaJsonUtil.get_str(grow, "condition", "")
			var rhs: String = EvaJsonUtil.get_str(
				EvaConditionEval.parse_condition(gcond),
				"rhs",
				"",
			)
			if not rhs.is_empty():
				mocks.append({ "label": "%s = %s" % [var_id, rhs], "vars": { var_id: rhs } })
		proj.commands.append(CommandDef.create(cmd_id, "Выбор значения для %s" % var_id, mocks))

	var nid: String = ep.generate_node_id("cmd_%s" % cmd_id)
	var cmd_node: NodeDef = NodeDef.create(nid, NodeDef.TYPE_COMMAND)
	cmd_node.command_id = cmd_id
	cmd_node.payload_json = "{}"
	cmd_node.wait_for_result = true
	ep.nodes.append(cmd_node)
	_connect_frontier(ep, frontier, nid)
	return nid


static func _insert_implicit_threshold_command(
	proj: StoryProject,
	ep: EpisodeDef,
	frontier: Array[Dictionary],
	var_id: String,
	mid_cond: String,
	done_cond: String,
) -> String:
	var cmd_id: String = "update_%s" % var_id
	var mid_rhs: String = EvaJsonUtil.get_str(
		EvaConditionEval.parse_condition(mid_cond),
		"rhs",
		"50",
	)
	var done_rhs: String = EvaJsonUtil.get_str(
		EvaConditionEval.parse_condition(done_cond),
		"rhs",
		"95",
	)
	var mid_val: int = mid_rhs.to_int() if mid_rhs.is_valid_int() else 50
	var done_val: int = (done_rhs.to_int() + 3) if done_rhs.is_valid_int() else 95
	if not proj.has_command(cmd_id):
		proj.commands.append(
			CommandDef.create(
				cmd_id,
				"Интерактивный прогресс для %s" % var_id,
				[
					{ "label": "%s = %d" % [var_id, mid_val], "vars": { var_id: mid_val } },
					{ "label": "%s = %d" % [var_id, done_val], "vars": { var_id: done_val } },
				],
			)
		)

	var nid: String = ep.generate_node_id("cmd_%s" % cmd_id)
	var cmd_node: NodeDef = NodeDef.create(nid, NodeDef.TYPE_COMMAND)
	cmd_node.command_id = cmd_id
	cmd_node.payload_json = "{}"
	cmd_node.wait_for_result = true
	ep.nodes.append(cmd_node)
	_connect_frontier(ep, frontier, nid)
	return nid


static func _make_speech_node(ep: EpisodeDef, row: Dictionary) -> NodeDef:
	var raw_id: String = EvaJsonUtil.get_str(row, "id", "line")
	var nid: String = raw_id if not ep.has_node(raw_id) else ep.generate_node_id(raw_id)
	var sp: NodeDef = NodeDef.create(nid, NodeDef.TYPE_SPEECH)
	sp.actor_id = EvaJsonUtil.get_str(row, "speaker", "narrator")
	sp.emotion = EvaJsonUtil.get_str(row, "emotion", "")
	sp.text_ru = EvaJsonUtil.get_str(row, "ru", "")
	sp.text_en = EvaJsonUtil.get_str(row, "en", "")
	sp.notes = EvaJsonUtil.get_str(row, "notes", "")
	return sp


static func _connect_frontier(
	ep: EpisodeDef,
	frontier: Array[Dictionary],
	target_id: String,
) -> void:
	for item: Dictionary in frontier:
		var from_id: String = EvaJsonUtil.get_str(item, "node_id", "")
		var from_port: int = EvaJsonUtil.get_int(item, "port", 0)
		if not from_id.is_empty():
			var _ok: bool = ep.add_connection(from_id, from_port, target_id, 0)


static func _match_choice_reactions(
	choice_rows: Array[Dictionary],
	react_rows: Array[Dictionary],
) -> Array[Dictionary]:
	if react_rows.size() != choice_rows.size() or react_rows.is_empty():
		return []
	var ordered: Array[Dictionary] = []
	var used_indices: Dictionary[int, bool] = { }
	for crow: Dictionary in choice_rows:
		var assign: Dictionary = _extract_assignment_from_notes(
			EvaJsonUtil.get_str(crow, "notes", "")
		)
		var expected_var: String = EvaJsonUtil.get_str(assign, "var_id", "")
		var expected_val: String = EvaJsonUtil.get_str(assign, "value", "")
		if expected_var.is_empty() or expected_val.is_empty():
			return []
		var found_idx: int = -1
		for r_idx: int in range(react_rows.size()):
			if used_indices.has(r_idx):
				continue
			var rcond: String = EvaJsonUtil.get_str(react_rows[r_idx], "condition", "")
			var parsed: Dictionary = EvaConditionEval.parse_condition(rcond)
			if (
				EvaJsonUtil.get_bool(parsed, "valid", false)
				and EvaJsonUtil.get_str(parsed, "op", "") == "=="
				and EvaJsonUtil.get_str(parsed, "var_id", "") == expected_var
				and EvaJsonUtil.get_str(parsed, "rhs", "") == expected_val
			):
				found_idx = r_idx
				break
		if found_idx < 0:
			return []
		used_indices[found_idx] = true
		ordered.append(react_rows[found_idx])
	return ordered


static func _extract_assignment_from_notes(notes: String) -> Dictionary:
	var colon_idx: int = notes.rfind(":")
	if colon_idx < 0:
		return { }
	var tail: String = notes.substr(colon_idx + 1).strip_edges()
	if tail.ends_with("."):
		tail = tail.substr(0, tail.length() - 1).strip_edges()
	var eq_idx: int = tail.find("=")
	if eq_idx <= 0:
		return { }
	var lhs: String = tail.substr(0, eq_idx).strip_edges()
	var rhs: String = tail.substr(eq_idx + 1).strip_edges()
	if lhs.is_empty() or rhs.is_empty():
		return { }
	return { "var_id": lhs, "value": rhs }
