class_name EvaLiveRunner
extends Node

signal speech_shown(actor_id: String, emotion: String, text: String, line_id: String)
signal choices_offered(options: Array[Dictionary])
signal command_requested(command_id: String, payload: Dictionary)
signal variable_changed(var_id: String, new_value: String)
signal episode_changed(episode_id: String)
signal scenario_finished()

const MAX_AUTO_STEPS: int = 256

var state: EvaLiveState = EvaLiveState.new()

var _project: StoryProject = null
var _language: String = "ru"
var _episode_root: Node = null
var _nodes_by_id: Dictionary[String, EvaLiveNode] = { }
var _active_choice_next_ids: Array[String] = []
var _undo_stack: Array[Dictionary] = []
var _is_finished: bool = false
var _waiting_mode: String = ""
var _last_error: String = ""


func bind_project(project: StoryProject) -> void:
	reset()
	_project = project
	if _project != null:
		state.configure_schema(_project.variables)


func set_language(lang: String) -> void:
	var low: String = lang.strip_edges().to_lower()
	_language = "en" if low == "en" else "ru"
	if not _is_finished and not state.current_node_id.is_empty():
		_emit_current_pause_point()


func get_language() -> String:
	return _language


func is_finished() -> bool:
	return _is_finished


func get_waiting_mode() -> String:
	return _waiting_mode


func get_last_error() -> String:
	return _last_error


func can_step_back() -> bool:
	return not _undo_stack.is_empty()


func get_mounted_episode_root() -> Node:
	return _episode_root


func start(episode_id: String = "") -> bool:
	if _project == null or _project.episodes.is_empty():
		return false
	reset()
	state.configure_schema(_project.variables)

	var target_ep_id: String = episode_id
	if target_ep_id.is_empty():
		target_ep_id = _project.episodes[0].id
	if not _mount_episode(target_ep_id):
		return false

	var start_id: String = _find_start_node_id()
	if start_id.is_empty():
		return false
	state.current_node_id = start_id
	_step_until_pause()
	return true


func advance() -> void:
	if _is_finished or _waiting_mode != NodeDef.TYPE_SPEECH:
		return
	var cur: EvaLiveNode = _get_node(state.current_node_id)
	if not (cur is EvaLiveNode.SpeechNode):
		return
	_push_undo_snapshot()
	var speech: EvaLiveNode.SpeechNode = cur as EvaLiveNode.SpeechNode
	if speech.next_node_id.is_empty():
		_finish_scenario()
		return
	state.current_node_id = speech.next_node_id
	_step_until_pause()


func select_choice(index: int) -> bool:
	if _is_finished or _waiting_mode != NodeDef.TYPE_CHOICE:
		return false
	if index < 0 or index >= _active_choice_next_ids.size():
		return false
	_push_undo_snapshot()
	var next_id: String = _active_choice_next_ids[index]
	_active_choice_next_ids.clear()
	if next_id.is_empty():
		_finish_scenario()
		return true
	state.current_node_id = next_id
	_step_until_pause()
	return true


func complete_command(result_vars: Dictionary = { }) -> bool:
	if _is_finished or _waiting_mode != NodeDef.TYPE_COMMAND:
		return false
	var cur: EvaLiveNode = _get_node(state.current_node_id)
	if not (cur is EvaLiveNode.CommandNode):
		return false
	_push_undo_snapshot()
	for key_str: String in result_vars.keys():
		var new_val_str: String = state.set_var_value(key_str, "=", str(result_vars[key_str]))
		variable_changed.emit(key_str, new_val_str)

	var cmd: EvaLiveNode.CommandNode = cur as EvaLiveNode.CommandNode
	if cmd.next_node_id.is_empty():
		_finish_scenario()
		return true
	state.current_node_id = cmd.next_node_id
	_step_until_pause()
	return true


func step_back() -> bool:
	if _undo_stack.is_empty():
		return false
	var snap: Dictionary = _undo_stack.pop_back()
	var prev_ep: String = state.current_episode_id
	state.from_dict(snap)
	_is_finished = false
	if state.current_episode_id != prev_ep:
		var _mounted: bool = _mount_episode(state.current_episode_id)
	_emit_current_pause_point()
	return true


func reset() -> void:
	_undo_stack.clear()
	_active_choice_next_ids.clear()
	_nodes_by_id.clear()
	_is_finished = false
	_waiting_mode = ""
	_last_error = ""
	if _episode_root != null:
		remove_child(_episode_root)
		_episode_root.queue_free()
		_episode_root = null
	state.reset()


func _exit_tree() -> void:
	reset()


func _push_undo_snapshot() -> void:
	_undo_stack.append(state.to_dict())


func _mount_episode(episode_id: String) -> bool:
	if _project == null:
		return false
	var ep: EpisodeDef = _project.get_episode(episode_id)
	if ep == null:
		return false

	if _episode_root != null:
		remove_child(_episode_root)
		_episode_root.queue_free()
		_episode_root = null
	_nodes_by_id.clear()

	_episode_root = _build_episode_node_tree(ep)
	add_child(_episode_root)
	for child: Node in _episode_root.get_children():
		if child is EvaLiveNode:
			var ln: EvaLiveNode = child as EvaLiveNode
			_nodes_by_id[ln.node_id] = ln

	state.current_episode_id = episode_id
	episode_changed.emit(episode_id)
	return true


func _build_episode_node_tree(ep: EpisodeDef) -> Node:
	var root_node: Node = Node.new()
	root_node.name = "Episode_%s" % ep.id

	for nd: NodeDef in ep.nodes:
		var runtime_node: EvaLiveNode = null
		match nd.node_type:
			NodeDef.TYPE_START:
				var st: EvaLiveNode.StartNode = EvaLiveNode.StartNode.new()
				st.next_node_id = ep.get_first_outgoing_target(nd.id, 0)
				runtime_node = st
			NodeDef.TYPE_SPEECH:
				var sp: EvaLiveNode.SpeechNode = EvaLiveNode.SpeechNode.new()
				sp.actor_id = nd.actor_id
				sp.emotion = nd.emotion
				sp.text_key = "%s.%s" % [ep.id, nd.id]
				sp.text_ru = nd.text_ru
				sp.text_en = nd.text_en
				sp.notes = nd.notes
				sp.next_node_id = ep.get_first_outgoing_target(nd.id, 0)
				runtime_node = sp
			NodeDef.TYPE_CHOICE:
				var ch: EvaLiveNode.ChoiceNode = EvaLiveNode.ChoiceNode.new()
				for i: int in range(nd.choices.size()):
					var opt: Dictionary = nd.choices[i]
					var opt_id: String = EvaJsonUtil.get_str(opt, "id", "").strip_edges()
					if opt_id.is_empty():
						opt_id = "opt_%d" % i
					ch.options.append(
						{
							"id": opt_id,
							"text_key": "%s.%s.%s" % [ep.id, nd.id, opt_id],
							"text_ru": EvaJsonUtil.get_str(opt, "text_ru", ""),
							"text_en": EvaJsonUtil.get_str(opt, "text_en", ""),
							"condition": EvaJsonUtil.get_str(opt, "condition", ""),
							"next_node_id": ep.get_first_outgoing_target(nd.id, i),
						}
					)
				runtime_node = ch
			NodeDef.TYPE_BRANCH:
				var br: EvaLiveNode.BranchNode = EvaLiveNode.BranchNode.new()
				for i: int in range(nd.branches.size()):
					var item: Dictionary = nd.branches[i]
					br.branches.append(
						{
							"condition": EvaJsonUtil.get_str(item, "condition", ""),
							"label": EvaJsonUtil.get_str(item, "label", ""),
							"next_node_id": ep.get_first_outgoing_target(nd.id, i),
						}
					)
				br.else_next_node_id = ep.get_first_outgoing_target(nd.id, nd.branches.size())
				runtime_node = br
			NodeDef.TYPE_SET_VAR:
				var sv: EvaLiveNode.SetVarNode = EvaLiveNode.SetVarNode.new()
				sv.var_id = nd.var_id
				sv.op = nd.op
				sv.value = nd.value
				sv.next_node_id = ep.get_first_outgoing_target(nd.id, 0)
				runtime_node = sv
			NodeDef.TYPE_COMMAND:
				var cm: EvaLiveNode.CommandNode = EvaLiveNode.CommandNode.new()
				cm.command_id = nd.command_id
				cm.payload_json = nd.payload_json
				cm.wait_for_result = nd.wait_for_result
				cm.next_node_id = ep.get_first_outgoing_target(nd.id, 0)
				runtime_node = cm
			NodeDef.TYPE_END:
				var en: EvaLiveNode.EndNode = EvaLiveNode.EndNode.new()
				en.next_episode_id = nd.next_episode_id
				runtime_node = en
			_:
				continue

		runtime_node.node_id = nd.id
		runtime_node.name = nd.id
		root_node.add_child(runtime_node)

	return root_node


func _find_start_node_id() -> String:
	for key_str: String in _nodes_by_id.keys():
		var ln: EvaLiveNode = _nodes_by_id[key_str]
		if ln is EvaLiveNode.StartNode:
			return ln.node_id
	return ""


func _get_node(node_id: String) -> EvaLiveNode:
	if not _nodes_by_id.has(node_id):
		return null
	return _nodes_by_id[node_id]


func _step_until_pause() -> void:
	var steps: int = 0
	while steps < MAX_AUTO_STEPS:
		steps += 1
		var cur: EvaLiveNode = _get_node(state.current_node_id)
		if cur == null:
			_finish_scenario()
			return

		state.history.append("%s:%s" % [state.current_episode_id, cur.node_id])

		if cur is EvaLiveNode.StartNode:
			var st: EvaLiveNode.StartNode = cur as EvaLiveNode.StartNode
			if st.next_node_id.is_empty():
				_finish_scenario()
				return
			state.current_node_id = st.next_node_id
			continue

		if cur is EvaLiveNode.SetVarNode:
			var sv: EvaLiveNode.SetVarNode = cur as EvaLiveNode.SetVarNode
			var new_val_str: String = state.set_var_value(sv.var_id, sv.op, sv.value)
			variable_changed.emit(sv.var_id, new_val_str)
			if sv.next_node_id.is_empty():
				_finish_scenario()
				return
			state.current_node_id = sv.next_node_id
			continue

		if cur is EvaLiveNode.BranchNode:
			var br: EvaLiveNode.BranchNode = cur as EvaLiveNode.BranchNode
			var chosen_next: String = br.else_next_node_id
			for item: Dictionary in br.branches:
				var cond: String = EvaJsonUtil.get_str(item, "condition", "")
				if EvaConditionEval.evaluate(cond, state.vars, state.get_var_types()):
					chosen_next = EvaJsonUtil.get_str(item, "next_node_id", "")
					break
			if chosen_next.is_empty():
				_finish_scenario()
				return
			state.current_node_id = chosen_next
			continue

		if cur is EvaLiveNode.CommandNode:
			var cm: EvaLiveNode.CommandNode = cur as EvaLiveNode.CommandNode
			var payload: Dictionary = EvaJsonUtil.parse_dict(cm.payload_json)
			if cm.wait_for_result:
				_waiting_mode = NodeDef.TYPE_COMMAND
				command_requested.emit(cm.command_id, payload)
				return
			command_requested.emit(cm.command_id, payload)
			if cm.next_node_id.is_empty():
				_finish_scenario()
				return
			state.current_node_id = cm.next_node_id
			continue

		if cur is EvaLiveNode.SpeechNode:
			_waiting_mode = NodeDef.TYPE_SPEECH
			_emit_speech(cur as EvaLiveNode.SpeechNode)
			return

		if cur is EvaLiveNode.ChoiceNode:
			_waiting_mode = NodeDef.TYPE_CHOICE
			_emit_choices(cur as EvaLiveNode.ChoiceNode)
			return

		if cur is EvaLiveNode.EndNode:
			var en: EvaLiveNode.EndNode = cur as EvaLiveNode.EndNode
			if not en.next_episode_id.is_empty():
				if _mount_episode(en.next_episode_id):
					var next_start: String = _find_start_node_id()
					if not next_start.is_empty():
						state.current_node_id = next_start
						continue
			_finish_scenario()
			return

	_finish_scenario()


func _emit_current_pause_point() -> void:
	var cur: EvaLiveNode = _get_node(state.current_node_id)
	if cur == null:
		return
	if cur is EvaLiveNode.SpeechNode:
		_waiting_mode = NodeDef.TYPE_SPEECH
		_emit_speech(cur as EvaLiveNode.SpeechNode)
	elif cur is EvaLiveNode.ChoiceNode:
		_waiting_mode = NodeDef.TYPE_CHOICE
		_emit_choices(cur as EvaLiveNode.ChoiceNode)
	elif cur is EvaLiveNode.CommandNode:
		var cm: EvaLiveNode.CommandNode = cur as EvaLiveNode.CommandNode
		_waiting_mode = NodeDef.TYPE_COMMAND
		command_requested.emit(cm.command_id, EvaJsonUtil.parse_dict(cm.payload_json))


func _emit_speech(sp: EvaLiveNode.SpeechNode) -> void:
	var txt: String = sp.text_en if (_language == "en" and not sp.text_en.is_empty()) else sp.text_ru
	speech_shown.emit(sp.actor_id, sp.emotion, txt, sp.node_id)


func _emit_choices(ch: EvaLiveNode.ChoiceNode) -> void:
	var offered: Array[Dictionary] = []
	_active_choice_next_ids.clear()
	for i: int in range(ch.options.size()):
		var opt: Dictionary = ch.options[i]
		var cond: String = EvaJsonUtil.get_str(opt, "condition", "")
		if not EvaConditionEval.evaluate(cond, state.vars, state.get_var_types()):
			continue
		var txt_ru: String = EvaJsonUtil.get_str(opt, "text_ru", "")
		var txt_en: String = EvaJsonUtil.get_str(opt, "text_en", "")
		var txt: String = txt_en if (_language == "en" and not txt_en.is_empty()) else txt_ru
		var offered_idx: int = offered.size()
		offered.append(
			{
				"index": offered_idx,
				"port": i,
				"id": EvaJsonUtil.get_str(opt, "id", "opt_%d" % i),
				"text": txt,
			}
		)
		_active_choice_next_ids.append(EvaJsonUtil.get_str(opt, "next_node_id", ""))
	choices_offered.emit(offered)
	if offered.is_empty():
		_last_error = "CHOICE '%s' has 0 available options" % ch.node_id
		_finish_scenario()


func _finish_scenario() -> void:
	_is_finished = true
	_waiting_mode = ""
	scenario_finished.emit()
