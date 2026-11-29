class_name EvaGraphNode
extends GraphNode

var node_def_id: String = ""
var _node_type: String = NodeDef.TYPE_SPEECH
var _sim_active: bool = false
var _last_slot_count: int = 0
var _summary_label: Label = null
var _port_labels: Array[Label] = []


func setup_from_def(nd: NodeDef, project: StoryProject, graph_name: String = "") -> void:
	node_def_id = nd.id
	name = graph_name if not graph_name.is_empty() else nd.id
	_node_type = nd.node_type
	position_offset = nd.position
	resizable = false
	custom_minimum_size = Vector2(240.0, 0.0)
	title = "[%s] %s" % [EvaEditorTheme.get_node_type_label(nd.node_type), nd.id]

	_apply_node_style()
	_rebuild_slots(nd, project)


func update_in_place(nd: NodeDef, project: StoryProject) -> bool:
	node_def_id = nd.id
	title = "[%s] %s" % [EvaEditorTheme.get_node_type_label(nd.node_type), nd.id]
	var desired_slots: int = maxi(1, nd.get_output_port_count())
	if nd.node_type != _node_type or desired_slots != _last_slot_count:
		_node_type = nd.node_type
		_apply_node_style()
		_rebuild_slots(nd, project)
		return false

	if nd.node_type == NodeDef.TYPE_CHOICE or nd.node_type == NodeDef.TYPE_BRANCH:
		var out_count: int = nd.get_output_port_count()
		for i: int in range(_port_labels.size()):
			var lbl: Label = _port_labels[i]
			if i < out_count:
				lbl.text = nd.get_output_port_label(i)
			else:
				lbl.text = "(нет вариантов)"
	elif _summary_label != null:
		_summary_label.text = _build_summary_text(nd, project)
	return true


func set_sim_active(active: bool) -> void:
	if _sim_active == active:
		return
	_sim_active = active
	_apply_node_style()


func _apply_node_style() -> void:
	var header_col: Color = EvaEditorTheme.get_node_header_color(_node_type)
	var border_col: Color = (
		EvaEditorTheme.BORDER_SIM_ACTIVE if _sim_active else EvaEditorTheme.BORDER_SUBTLE
	)
	var border_w: int = 3 if _sim_active else 1

	var title_sb: StyleBoxFlat = EvaEditorTheme.make_flat_box(
		header_col,
		border_col,
		border_w,
		4,
		8,
		5,
	)
	title_sb.corner_radius_bottom_left = 0
	title_sb.corner_radius_bottom_right = 0

	var title_sel_sb: StyleBoxFlat = EvaEditorTheme.make_flat_box(
		header_col.lightened(0.14),
		EvaEditorTheme.BORDER_SIM_ACTIVE if _sim_active else EvaEditorTheme.BORDER_ACCENT,
		2 if not _sim_active else 3,
		4,
		8,
		5,
	)
	title_sel_sb.corner_radius_bottom_left = 0
	title_sel_sb.corner_radius_bottom_right = 0

	var body_sb: StyleBoxFlat = EvaEditorTheme.make_flat_box(
		EvaEditorTheme.BG_CARD,
		border_col,
		border_w,
		4,
		8,
		6,
	)
	body_sb.corner_radius_top_left = 0
	body_sb.corner_radius_top_right = 0

	var body_sel_sb: StyleBoxFlat = EvaEditorTheme.make_flat_box(
		EvaEditorTheme.BG_CARD.lightened(0.06),
		EvaEditorTheme.BORDER_SIM_ACTIVE if _sim_active else EvaEditorTheme.BORDER_ACCENT,
		2 if not _sim_active else 3,
		4,
		8,
		6,
	)
	body_sel_sb.corner_radius_top_left = 0
	body_sel_sb.corner_radius_top_right = 0

	add_theme_stylebox_override("titlebar", title_sb)
	add_theme_stylebox_override("titlebar_selected", title_sel_sb)
	add_theme_stylebox_override("panel", body_sb)
	add_theme_stylebox_override("panel_selected", body_sel_sb)


func _rebuild_slots(nd: NodeDef, project: StoryProject) -> void:
	clear_all_slots()
	_summary_label = null
	_port_labels.clear()
	for child: Node in get_children():
		remove_child(child)
		child.queue_free()

	var has_in: bool = nd.has_input_port()
	var out_count: int = nd.get_output_port_count()
	var out_color: Color = _port_color_for_type(nd.node_type)

	if nd.node_type == NodeDef.TYPE_CHOICE or nd.node_type == NodeDef.TYPE_BRANCH:
		var row_count: int = maxi(1, out_count)
		_last_slot_count = row_count
		for i: int in range(row_count):
			var row: HBoxContainer = HBoxContainer.new()
			row.custom_minimum_size = Vector2(220.0, 22.0)
			var lbl: Label = Label.new()
			lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			lbl.clip_text = true
			if i < out_count:
				lbl.text = nd.get_output_port_label(i)
			else:
				lbl.text = "(нет вариантов)"
				lbl.add_theme_color_override("font_color", EvaEditorTheme.TEXT_MUTED)
			row.add_child(lbl)
			add_child(row)
			_port_labels.append(lbl)
			var left_on: bool = has_in and i == 0
			var right_on: bool = i < out_count
			set_slot(i, left_on, 0, EvaEditorTheme.PORT_COLOR_FLOW, right_on, 0, out_color)
		return

	_last_slot_count = 1
	_summary_label = Label.new()
	_summary_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_summary_label.custom_minimum_size = Vector2(220.0, 26.0)
	_summary_label.text = _build_summary_text(nd, project)
	add_child(_summary_label)
	set_slot(0, has_in, 0, EvaEditorTheme.PORT_COLOR_FLOW, out_count > 0, 0, out_color)


func _port_color_for_type(node_type: String) -> Color:
	if node_type == NodeDef.TYPE_CHOICE:
		return EvaEditorTheme.PORT_COLOR_CHOICE
	if node_type == NodeDef.TYPE_BRANCH:
		return EvaEditorTheme.PORT_COLOR_BRANCH
	return EvaEditorTheme.PORT_COLOR_FLOW


func _build_summary_text(nd: NodeDef, project: StoryProject) -> String:
	match nd.node_type:
		NodeDef.TYPE_START:
			return "Точка входа эпизода"
		NodeDef.TYPE_SPEECH:
			var spk_name: String = nd.actor_id
			if project != null:
				var actor: ActorDef = project.get_actor(nd.actor_id)
				if actor != null:
					spk_name = actor.display_name
			var header: String = (
				spk_name if nd.emotion.is_empty() else "%s (%s)" % [spk_name, nd.emotion]
			)
			var snippet: String = nd.text_ru.replace("\n", " ")
			if snippet.length() > 70:
				snippet = snippet.substr(0, 67) + "..."
			if snippet.is_empty():
				snippet = "(пустой текст)"
			return "%s:\n%s" % [header, snippet]
		NodeDef.TYPE_SET_VAR:
			return "%s %s %s" % [nd.var_id, nd.op, nd.value]
		NodeDef.TYPE_COMMAND:
			var wait_tag: String = "ждать ответ" if nd.wait_for_result else "без ожидания"
			return "%s (%s)" % [nd.command_id, wait_tag]
		NodeDef.TYPE_END:
			if nd.next_episode_id.is_empty():
				return "Конец сценария"
			return "Переход к: %s" % nd.next_episode_id
		_:
			return nd.id
