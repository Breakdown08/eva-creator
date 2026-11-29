class_name NodeInspectorPanel
extends ScrollContainer

signal node_modified(node_id: String)
signal node_ports_changed(node_id: String)
signal node_renamed(old_id: String, new_id: String)

var _project: StoryProject = null
var _episode: EpisodeDef = null
var _node: NodeDef = null
var _content: VBoxContainer = null


func _ready() -> void:
	name = "Инспектор"
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED

	_content = VBoxContainer.new()
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.add_theme_constant_override("separation", 8)
	add_child(_content)
	_show_empty()


func inspect_node(project: StoryProject, episode: EpisodeDef, node_def: NodeDef) -> void:
	_project = project
	_episode = episode
	_node = node_def
	_rebuild_ui()


func refresh() -> void:
	_rebuild_ui()


func _clear_content() -> void:
	for child: Node in _content.get_children():
		_content.remove_child(child)
		child.queue_free()


func _show_empty() -> void:
	_clear_content()
	var lbl: Label = Label.new()
	lbl.text = "Выберите узел на графе для редактирования."
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.add_theme_color_override("font_color", EvaEditorTheme.TEXT_MUTED)
	_content.add_child(lbl)


func _rebuild_ui() -> void:
	if _node == null or _episode == null or _project == null:
		_show_empty()
		return

	_clear_content()

	var header: Label = Label.new()
	header.text = "Тип узла: %s" % EvaEditorTheme.get_node_type_label(_node.node_type)
	header.add_theme_color_override("font_color", EvaEditorTheme.TEXT_PRIMARY)
	_content.add_child(header)

	var id_row: HBoxContainer = HBoxContainer.new()
	var id_lbl: Label = Label.new()
	id_lbl.text = "ID:"
	id_row.add_child(id_lbl)

	var id_edit: LineEdit = LineEdit.new()
	id_edit.text = _node.id
	id_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	id_row.add_child(id_edit)

	var rename_err: Label = Label.new()
	rename_err.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rename_err.add_theme_color_override("font_color", EvaEditorTheme.TEXT_ERROR)
	rename_err.visible = false

	var rename_btn: Button = Button.new()
	rename_btn.text = "Переименовать"
	rename_btn.focus_mode = Control.FOCUS_NONE
	var _cr: int = rename_btn.pressed.connect(
		func() -> void:
			var old_id: String = _node.id
			var new_id: String = id_edit.text.strip_edges()
			if new_id == old_id:
				rename_err.visible = false
				return
			if not EpisodeDef.is_valid_id(new_id):
				rename_err.text = "ID узла: допустимы только A-Z, a-z, 0-9, _, -."
				rename_err.visible = true
				return
			if _episode.has_node(new_id):
				rename_err.text = "Узел с ID '%s' уже существует." % new_id
				rename_err.visible = true
				return
			if _episode.rename_node(old_id, new_id):
				rename_err.visible = false
				node_renamed.emit(old_id, new_id),
	)
	id_row.add_child(rename_btn)
	_content.add_child(id_row)
	_content.add_child(rename_err)

	var sep: HSeparator = HSeparator.new()
	_content.add_child(sep)

	match _node.node_type:
		NodeDef.TYPE_START:
			var info: Label = Label.new()
			info.text = "Точка входа эпизода. В каждом эпизоде должен быть ровно один узел START."
			info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			_content.add_child(info)
		NodeDef.TYPE_SPEECH:
			_build_speech_fields()
		NodeDef.TYPE_CHOICE:
			_build_choice_fields()
		NodeDef.TYPE_BRANCH:
			_build_branch_fields()
		NodeDef.TYPE_SET_VAR:
			_build_set_var_fields()
		NodeDef.TYPE_COMMAND:
			_build_command_fields()
		NodeDef.TYPE_END:
			_build_end_fields()
		_:
			pass


func _build_speech_fields() -> void:
	_add_label("Актор:")
	var actor_opt: OptionButton = OptionButton.new()
	actor_opt.focus_mode = Control.FOCUS_NONE
	var selected_actor_idx: int = -1
	var offset: int = 0
	if _node.actor_id.is_empty() or not _project.has_actor(_node.actor_id):
		var placeholder: String = (
			"(не выбран)" if _node.actor_id.is_empty() else "(отсутствует: %s)" % _node.actor_id
		)
		actor_opt.add_item(placeholder)
		actor_opt.set_item_metadata(0, _node.actor_id)
		actor_opt.set_item_disabled(0, true)
		selected_actor_idx = 0
		offset = 1
	for i: int in range(_project.actors.size()):
		var a: ActorDef = _project.actors[i]
		actor_opt.add_item("%s (%s)" % [a.display_name, a.id])
		actor_opt.set_item_metadata(i + offset, a.id)
		if a.id == _node.actor_id:
			selected_actor_idx = i + offset
	if selected_actor_idx >= 0:
		actor_opt.select(selected_actor_idx)
	_content.add_child(actor_opt)

	_add_label("Эмоция:")
	var emo_opt: OptionButton = OptionButton.new()
	emo_opt.focus_mode = Control.FOCUS_NONE
	_populate_emotion_option(emo_opt, _node.actor_id, _node.emotion)
	_content.add_child(emo_opt)

	var _ca: int = actor_opt.item_selected.connect(
		func(idx: int) -> void:
			var aid: String = str(actor_opt.get_item_metadata(idx))
			_node.actor_id = aid
			var actor: ActorDef = _project.get_actor(aid)
			if actor != null and not actor.has_emotion(_node.emotion):
				_node.emotion = ""
			_populate_emotion_option(emo_opt, aid, _node.emotion)
			node_modified.emit(_node.id),
	)
	var _ce: int = emo_opt.item_selected.connect(
		func(idx: int) -> void:
			_node.emotion = str(emo_opt.get_item_metadata(idx))
			node_modified.emit(_node.id),
	)

	var ru_header: HBoxContainer = HBoxContainer.new()
	var ru_lbl: Label = Label.new()
	ru_lbl.text = "Текст (RU):"
	ru_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ru_header.add_child(ru_lbl)

	var ru_counter: Label = Label.new()
	_update_counter_label(ru_counter, _node.text_ru.length(), EvaGraphValidator.SPEECH_CHAR_LIMIT)
	ru_header.add_child(ru_counter)
	_content.add_child(ru_header)

	var ru_edit: TextEdit = TextEdit.new()
	ru_edit.custom_minimum_size = Vector2(0.0, 110.0)
	ru_edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	ru_edit.text = _node.text_ru
	var _cru: int = ru_edit.text_changed.connect(
		func() -> void:
			_node.text_ru = ru_edit.text
			_update_counter_label(
				ru_counter,
				_node.text_ru.length(),
				EvaGraphValidator.SPEECH_CHAR_LIMIT,
			)
			node_modified.emit(_node.id),
	)
	_content.add_child(ru_edit)

	var en_header: HBoxContainer = HBoxContainer.new()
	var en_lbl: Label = Label.new()
	en_lbl.text = "Текст (EN):"
	en_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	en_header.add_child(en_lbl)

	var en_counter: Label = Label.new()
	_update_counter_label(
		en_counter,
		_node.text_en.length(),
		EvaGraphValidator.SPEECH_CHAR_LIMIT,
		true,
	)
	en_header.add_child(en_counter)
	_content.add_child(en_header)

	var en_edit: TextEdit = TextEdit.new()
	en_edit.custom_minimum_size = Vector2(0.0, 85.0)
	en_edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	en_edit.text = _node.text_en
	var _cen: int = en_edit.text_changed.connect(
		func() -> void:
			_node.text_en = en_edit.text
			_update_counter_label(
				en_counter,
				_node.text_en.length(),
				EvaGraphValidator.SPEECH_CHAR_LIMIT,
				true,
			)
			node_modified.emit(_node.id),
	)
	_content.add_child(en_edit)

	_add_label("Заметки режиссёру / художнику:")
	var notes_edit: LineEdit = LineEdit.new()
	notes_edit.text = _node.notes
	var _cn: int = notes_edit.text_changed.connect(
		func(new_text: String) -> void:
			_node.notes = new_text
			node_modified.emit(_node.id),
	)
	_content.add_child(notes_edit)


func _build_choice_fields() -> void:
	_add_label("Варианты ответа (порт на каждый вариант):")
	for i: int in range(_node.choices.size()):
		var ch: Dictionary = _node.choices[i]
		var card: PanelContainer = PanelContainer.new()
		card.add_theme_stylebox_override(
			"panel",
			EvaEditorTheme.make_flat_box(
				EvaEditorTheme.BG_CARD,
				EvaEditorTheme.BORDER_SUBTLE,
				1,
				4,
				8,
				8,
			),
		)
		var v: VBoxContainer = VBoxContainer.new()
		card.add_child(v)

		var top_row: HBoxContainer = HBoxContainer.new()
		var port_lbl: Label = Label.new()
		port_lbl.text = "Порт %d" % i
		port_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		top_row.add_child(port_lbl)

		var cnt_lbl: Label = Label.new()
		var initial_ru: String = EvaJsonUtil.get_str(ch, "text_ru", "")
		_update_counter_label(cnt_lbl, initial_ru.length(), EvaGraphValidator.CHOICE_CHAR_LIMIT)
		top_row.add_child(cnt_lbl)

		var del_btn: Button = Button.new()
		del_btn.text = "Удалить"
		del_btn.focus_mode = Control.FOCUS_NONE
		var idx_capture: int = i
		var _cdel: int = del_btn.pressed.connect(
			func() -> void:
				_node.choices.remove_at(idx_capture)
				_episode.remove_output_port_and_shift(_node.id, idx_capture)
				_rebuild_ui()
				node_ports_changed.emit(_node.id),
		)
		top_row.add_child(del_btn)
		v.add_child(top_row)

		var oid_edit: LineEdit = LineEdit.new()
		oid_edit.placeholder_text = "ID варианта"
		oid_edit.text = EvaJsonUtil.get_str(ch, "id", "opt_%d" % (i + 1))
		var _coid: int = oid_edit.text_changed.connect(
			func(val: String) -> void:
				_node.choices[idx_capture]["id"] = val
				node_modified.emit(_node.id),
		)
		v.add_child(oid_edit)

		var tru_edit: LineEdit = LineEdit.new()
		tru_edit.placeholder_text = "Текст (RU)"
		tru_edit.text = initial_ru
		var _ctru: int = tru_edit.text_changed.connect(
			func(val: String) -> void:
				_node.choices[idx_capture]["text_ru"] = val
				_update_counter_label(cnt_lbl, val.length(), EvaGraphValidator.CHOICE_CHAR_LIMIT)
				node_modified.emit(_node.id),
		)
		v.add_child(tru_edit)

		var ten_edit: LineEdit = LineEdit.new()
		ten_edit.placeholder_text = "Текст (EN)"
		ten_edit.text = EvaJsonUtil.get_str(ch, "text_en", "")
		var _cten: int = ten_edit.text_changed.connect(
			func(val: String) -> void:
				_node.choices[idx_capture]["text_en"] = val
				node_modified.emit(_node.id),
		)
		v.add_child(ten_edit)

		var cond_edit: LineEdit = LineEdit.new()
		cond_edit.placeholder_text = "Условие показа (необязательно)"
		cond_edit.text = EvaJsonUtil.get_str(ch, "condition", "")
		var _ccond: int = cond_edit.text_changed.connect(
			func(val: String) -> void:
				_node.choices[idx_capture]["condition"] = val
				node_modified.emit(_node.id),
		)
		v.add_child(cond_edit)

		_content.add_child(card)

	var add_btn: Button = Button.new()
	add_btn.text = "+ Добавить вариант"
	add_btn.focus_mode = Control.FOCUS_NONE
	var _cadd: int = add_btn.pressed.connect(
		func() -> void:
			var next_num: int = _node.choices.size() + 1
			_node.choices.append(
				{
					"id": "opt_%d" % next_num,
					"text_ru": "Вариант %d" % next_num,
					"text_en": "Option %d" % next_num,
					"condition": "",
				}
			)
			_rebuild_ui()
			node_ports_changed.emit(_node.id),
	)
	_content.add_child(add_btn)


func _build_branch_fields() -> void:
	_add_label("Ветки условий (последний порт всегда else):")
	for i: int in range(_node.branches.size()):
		var br: Dictionary = _node.branches[i]
		var card: PanelContainer = PanelContainer.new()
		card.add_theme_stylebox_override(
			"panel",
			EvaEditorTheme.make_flat_box(
				EvaEditorTheme.BG_CARD,
				EvaEditorTheme.BORDER_SUBTLE,
				1,
				4,
				8,
				8,
			),
		)
		var v: VBoxContainer = VBoxContainer.new()
		card.add_child(v)

		var top_row: HBoxContainer = HBoxContainer.new()
		var plbl: Label = Label.new()
		plbl.text = "Порт %d" % i
		plbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		top_row.add_child(plbl)

		var del_btn: Button = Button.new()
		del_btn.text = "Удалить"
		del_btn.focus_mode = Control.FOCUS_NONE
		var idx_capture: int = i
		var _cdel: int = del_btn.pressed.connect(
			func() -> void:
				_node.branches.remove_at(idx_capture)
				_episode.remove_output_port_and_shift(_node.id, idx_capture)
				_rebuild_ui()
				node_ports_changed.emit(_node.id),
		)
		top_row.add_child(del_btn)
		v.add_child(top_row)

		var lbl_edit: LineEdit = LineEdit.new()
		lbl_edit.placeholder_text = "Подпись ветки"
		lbl_edit.text = EvaJsonUtil.get_str(br, "label", "")
		var _clbl: int = lbl_edit.text_changed.connect(
			func(val: String) -> void:
				_node.branches[idx_capture]["label"] = val
				node_modified.emit(_node.id),
		)
		v.add_child(lbl_edit)

		var cond_edit: LineEdit = LineEdit.new()
		cond_edit.placeholder_text = "Условие (например: beacon_lens == amber)"
		cond_edit.text = EvaJsonUtil.get_str(br, "condition", "")
		var _ccond: int = cond_edit.text_changed.connect(
			func(val: String) -> void:
				_node.branches[idx_capture]["condition"] = val
				node_modified.emit(_node.id),
		)
		v.add_child(cond_edit)
		_content.add_child(card)

	var else_lbl: Label = Label.new()
	else_lbl.text = "Порт %d: else (если ни одно условие не сработало)" % _node.branches.size()
	else_lbl.add_theme_color_override("font_color", EvaEditorTheme.TEXT_MUTED)
	_content.add_child(else_lbl)

	var add_btn: Button = Button.new()
	add_btn.text = "+ Добавить ветку"
	add_btn.focus_mode = Control.FOCUS_NONE
	var _cadd: int = add_btn.pressed.connect(
		func() -> void:
			var old_else_port: int = _node.branches.size()
			_node.branches.append(
				{ "label": "Ветка %d" % (_node.branches.size() + 1), "condition": "" }
			)
			# Shift existing else connection to the new last port
			for conn: ConnectionDef in _episode.connections:
				if conn.from_node == _node.id and conn.from_port == old_else_port:
					conn.from_port = old_else_port + 1
			_rebuild_ui()
			node_ports_changed.emit(_node.id),
	)
	_content.add_child(add_btn)


func _build_set_var_fields() -> void:
	_add_label("Переменная:")
	var var_opt: OptionButton = OptionButton.new()
	var_opt.focus_mode = Control.FOCUS_NONE
	var sel_idx: int = -1
	var offset: int = 0
	if _node.var_id.is_empty() or not _project.has_variable(_node.var_id):
		var placeholder: String = (
			"(не выбрана)" if _node.var_id.is_empty() else "(отсутствует: %s)" % _node.var_id
		)
		var_opt.add_item(placeholder)
		var_opt.set_item_metadata(0, _node.var_id)
		var_opt.set_item_disabled(0, true)
		sel_idx = 0
		offset = 1
	for i: int in range(_project.variables.size()):
		var v: VarDef = _project.variables[i]
		var_opt.add_item("%s (%s)" % [v.id, v.var_type])
		var_opt.set_item_metadata(i + offset, v.id)
		if v.id == _node.var_id:
			sel_idx = i + offset
	if sel_idx >= 0:
		var_opt.select(sel_idx)
	var _cv: int = var_opt.item_selected.connect(
		func(idx: int) -> void:
			_node.var_id = str(var_opt.get_item_metadata(idx))
			node_modified.emit(_node.id),
	)
	_content.add_child(var_opt)

	_add_label("Оператор:")
	var op_opt: OptionButton = OptionButton.new()
	op_opt.focus_mode = Control.FOCUS_NONE
	for i: int in range(NodeDef.VALID_OPS.size()):
		var op_str: String = NodeDef.VALID_OPS[i]
		op_opt.add_item(op_str)
		if op_str == _node.op:
			op_opt.select(i)
	var _cop: int = op_opt.item_selected.connect(
		func(idx: int) -> void:
			_node.op = op_opt.get_item_text(idx)
			node_modified.emit(_node.id),
	)
	_content.add_child(op_opt)

	_add_label("Значение:")
	var val_edit: LineEdit = LineEdit.new()
	val_edit.text = _node.value
	var _cval: int = val_edit.text_changed.connect(
		func(val: String) -> void:
			_node.value = val
			node_modified.emit(_node.id),
	)
	_content.add_child(val_edit)


func _build_command_fields() -> void:
	_add_label("Команда:")
	var cmd_opt: OptionButton = OptionButton.new()
	cmd_opt.focus_mode = Control.FOCUS_NONE
	var sel_idx: int = -1
	var offset: int = 0
	if _node.command_id.is_empty() or not _project.has_command(_node.command_id):
		var placeholder: String = (
			"(не выбрана)"
			if _node.command_id.is_empty()
			else "(отсутствует: %s)" % _node.command_id
		)
		cmd_opt.add_item(placeholder)
		cmd_opt.set_item_metadata(0, _node.command_id)
		cmd_opt.set_item_disabled(0, true)
		sel_idx = 0
		offset = 1
	for i: int in range(_project.commands.size()):
		var c: CommandDef = _project.commands[i]
		cmd_opt.add_item(c.id)
		cmd_opt.set_item_metadata(i + offset, c.id)
		if c.id == _node.command_id:
			sel_idx = i + offset
	if sel_idx >= 0:
		cmd_opt.select(sel_idx)
	var _cc: int = cmd_opt.item_selected.connect(
		func(idx: int) -> void:
			_node.command_id = str(cmd_opt.get_item_metadata(idx))
			node_modified.emit(_node.id),
	)
	_content.add_child(cmd_opt)

	_add_label("Payload JSON:")
	var payload_edit: TextEdit = TextEdit.new()
	payload_edit.custom_minimum_size = Vector2(0.0, 90.0)
	payload_edit.text = _node.payload_json
	var _cp: int = payload_edit.text_changed.connect(
		func() -> void:
			_node.payload_json = payload_edit.text
			node_modified.emit(_node.id),
	)
	_content.add_child(payload_edit)

	var wait_cb: CheckBox = CheckBox.new()
	wait_cb.text = "Ждать ответа от игры (wait_for_result)"
	wait_cb.focus_mode = Control.FOCUS_NONE
	wait_cb.button_pressed = _node.wait_for_result
	var _cw: int = wait_cb.toggled.connect(
		func(pressed: bool) -> void:
			_node.wait_for_result = pressed
			node_modified.emit(_node.id),
	)
	_content.add_child(wait_cb)


func _build_end_fields() -> void:
	_add_label("Следующий эпизод:")
	var ep_opt: OptionButton = OptionButton.new()
	ep_opt.focus_mode = Control.FOCUS_NONE
	ep_opt.add_item("(Конец сценария)")
	ep_opt.set_item_metadata(0, "")
	var sel_idx: int = 0
	var offset: int = 1
	if not _node.next_episode_id.is_empty() and not _project.has_episode(_node.next_episode_id):
		ep_opt.add_item("(отсутствует: %s)" % _node.next_episode_id)
		ep_opt.set_item_metadata(1, _node.next_episode_id)
		ep_opt.set_item_disabled(1, true)
		sel_idx = 1
		offset = 2
	for i: int in range(_project.episodes.size()):
		var ep: EpisodeDef = _project.episodes[i]
		ep_opt.add_item("%s — %s" % [ep.id, ep.title])
		ep_opt.set_item_metadata(i + offset, ep.id)
		if ep.id == _node.next_episode_id:
			sel_idx = i + offset
	ep_opt.select(sel_idx)
	var _ce: int = ep_opt.item_selected.connect(
		func(idx: int) -> void:
			_node.next_episode_id = str(ep_opt.get_item_metadata(idx))
			node_modified.emit(_node.id),
	)
	_content.add_child(ep_opt)


func _populate_emotion_option(opt: OptionButton, actor_id: String, current_emotion: String) -> void:
	opt.clear()
	opt.add_item("(без эмоции)")
	opt.set_item_metadata(0, "")
	var sel_idx: int = 0
	var actor: ActorDef = _project.get_actor(actor_id)
	var offset: int = 1
	if not current_emotion.is_empty() and (actor == null or not actor.has_emotion(current_emotion)):
		opt.add_item("(отсутствует: %s)" % current_emotion)
		opt.set_item_metadata(1, current_emotion)
		opt.set_item_disabled(1, true)
		sel_idx = 1
		offset = 2
	if actor != null:
		for i: int in range(actor.emotions.size()):
			var emo: String = actor.emotions[i]
			opt.add_item(emo)
			opt.set_item_metadata(i + offset, emo)
			if emo == current_emotion:
				sel_idx = i + offset
	opt.select(sel_idx)


func _add_label(text: String) -> void:
	var lbl: Label = Label.new()
	lbl.text = text
	lbl.add_theme_color_override("font_color", EvaEditorTheme.TEXT_MUTED)
	_content.add_child(lbl)


func _update_counter_label(
	lbl: Label,
	cur_len: int,
	limit: int,
	optional_empty: bool = false,
) -> void:
	lbl.text = "%d / %d" % [cur_len, limit]
	if cur_len > limit:
		lbl.add_theme_color_override("font_color", EvaEditorTheme.TEXT_WARN)
	elif cur_len == 0 and not optional_empty:
		lbl.add_theme_color_override("font_color", EvaEditorTheme.TEXT_ERROR)
	elif cur_len == 0:
		lbl.add_theme_color_override("font_color", EvaEditorTheme.TEXT_MUTED)
	else:
		lbl.add_theme_color_override("font_color", EvaEditorTheme.TEXT_OK)
