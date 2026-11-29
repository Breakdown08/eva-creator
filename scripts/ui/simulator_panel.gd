class_name SimulatorPanel
extends VBoxContainer

signal active_node_changed(episode_id: String, node_id: String)

var _project: StoryProject = null
var _runner: EvaLiveRunner = null
var _language: String = "ru"
var _active_episode_id: String = ""

var _status_lbl: Label = null
var _transcript_scroll: ScrollContainer = null
var _transcript_box: VBoxContainer = null
var _actions_box: VBoxContainer = null
var _vars_grid: GridContainer = null
var _btn_next: Button = null
var _btn_back: Button = null


func _ready() -> void:
	name = "Симулятор"
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 6)

	_runner = EvaLiveRunner.new()
	_runner.name = "LiveRunner"
	add_child(_runner)
	var _c1: int = _runner.speech_shown.connect(_on_speech_shown)
	var _c2: int = _runner.choices_offered.connect(_on_choices_offered)
	var _c3: int = _runner.command_requested.connect(_on_command_requested)
	var _c4: int = _runner.variable_changed.connect(_on_variable_changed)
	var _c5: int = _runner.episode_changed.connect(_on_episode_changed)
	var _c6: int = _runner.scenario_finished.connect(_on_scenario_finished)

	_build_ui()


func bind_project(project: StoryProject) -> void:
	_project = project
	_runner.bind_project(_project)
	_clear_transcript()
	_clear_actions()
	_refresh_vars_table()
	_status_lbl.text = "Готов к симуляции."


func set_active_episode(episode_id: String) -> void:
	_active_episode_id = episode_id


func set_language(lang: String) -> void:
	_language = "en" if lang.to_lower() == "en" else "ru"
	_runner.set_language(_language)


func start_simulation(episode_id: String = "") -> bool:
	if _project == null:
		return false
	var target_ep: String = episode_id if not episode_id.is_empty() else _active_episode_id
	_runner.bind_project(_project)
	_runner.set_language(_language)
	_clear_transcript()
	_clear_actions()
	var ok: bool = _runner.start(target_ep)
	_refresh_vars_table()
	if not ok:
		_status_lbl.text = "Не удалось запустить симуляцию (проверьте узел START)."
	return ok


func get_runner() -> EvaLiveRunner:
	return _runner


func _build_ui() -> void:
	var ctrl_bar: HFlowContainer = HFlowContainer.new()
	ctrl_bar.add_theme_constant_override("h_separation", 6)
	ctrl_bar.add_theme_constant_override("v_separation", 4)

	var btn_start: Button = Button.new()
	btn_start.text = "Сначала"
	btn_start.focus_mode = Control.FOCUS_NONE
	var _cs: int = btn_start.pressed.connect(
		func() -> void:
			var _ok: bool = start_simulation(_active_episode_id),
	)
	ctrl_bar.add_child(btn_start)

	_btn_next = Button.new()
	_btn_next.text = "Далее »"
	_btn_next.focus_mode = Control.FOCUS_NONE
	var _cn: int = _btn_next.pressed.connect(
		func() -> void:
			_runner.advance(),
	)
	ctrl_bar.add_child(_btn_next)

	_btn_back = Button.new()
	_btn_back.text = "« Шаг назад"
	_btn_back.focus_mode = Control.FOCUS_NONE
	var _cb: int = _btn_back.pressed.connect(_on_step_back_pressed)
	ctrl_bar.add_child(_btn_back)

	add_child(ctrl_bar)

	_status_lbl = Label.new()
	_status_lbl.text = "Нажмите «Сначала» для запуска прогона."
	_status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_lbl.add_theme_color_override("font_color", EvaEditorTheme.TEXT_MUTED)
	add_child(_status_lbl)

	_transcript_scroll = ScrollContainer.new()
	_transcript_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_transcript_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_transcript_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED

	_transcript_box = VBoxContainer.new()
	_transcript_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_transcript_box.add_theme_constant_override("separation", 6)
	_transcript_scroll.add_child(_transcript_box)
	add_child(_transcript_scroll)

	var act_sep: HSeparator = HSeparator.new()
	add_child(act_sep)

	var act_title: Label = Label.new()
	act_title.text = "Действия:"
	act_title.add_theme_color_override("font_color", EvaEditorTheme.TEXT_MUTED)
	add_child(act_title)

	_actions_box = VBoxContainer.new()
	_actions_box.add_theme_constant_override("separation", 6)
	add_child(_actions_box)

	var var_sep: HSeparator = HSeparator.new()
	add_child(var_sep)

	var var_title: Label = Label.new()
	var_title.text = "Переменные (ScenarioState):"
	var_title.add_theme_color_override("font_color", EvaEditorTheme.TEXT_MUTED)
	add_child(var_title)

	var var_scroll: ScrollContainer = ScrollContainer.new()
	var_scroll.custom_minimum_size = Vector2(0.0, 110.0)
	var_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_vars_grid = GridContainer.new()
	_vars_grid.columns = 3
	_vars_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_vars_grid.add_theme_constant_override("h_separation", 10)
	_vars_grid.add_theme_constant_override("v_separation", 4)
	var_scroll.add_child(_vars_grid)
	add_child(var_scroll)


func _on_speech_shown(actor_id: String, emotion: String, text: String, line_id: String) -> void:
	var speaker_label: String = actor_id
	var accent: Color = EvaEditorTheme.BORDER_ACCENT
	if _project != null:
		var actor: ActorDef = _project.get_actor(actor_id)
		if actor != null:
			speaker_label = actor.display_name
			if Color.html_is_valid(actor.color):
				accent = Color.html(actor.color)
	if not emotion.is_empty():
		speaker_label = "%s (%s)" % [speaker_label, emotion]

	_append_card(speaker_label, text, accent)
	_status_lbl.text = "Реплика: %s [%s]" % [line_id, _language.to_upper()]
	_clear_actions()
	_btn_next.disabled = false

	var next_btn: Button = Button.new()
	next_btn.text = "Далее »"
	next_btn.focus_mode = Control.FOCUS_NONE
	var _cn: int = next_btn.pressed.connect(
		func() -> void:
			_runner.advance(),
	)
	_actions_box.add_child(next_btn)

	_refresh_vars_table()
	active_node_changed.emit(_runner.state.current_episode_id, _runner.state.current_node_id)


func _on_choices_offered(options: Array[Dictionary]) -> void:
	_status_lbl.text = "Выбор игрока (%d вар.)" % options.size()
	_clear_actions()
	_btn_next.disabled = true

	if options.is_empty():
		_append_card(
			"Предупреждение",
			"Нет доступных вариантов ответа (все условия ложны).",
			EvaEditorTheme.TEXT_WARN,
		)
		return

	for i: int in range(options.size()):
		var opt: Dictionary = options[i]
		var btn: Button = Button.new()
		btn.text = "%d. %s" % [i + 1, EvaJsonUtil.get_str(opt, "text", "Вариант")]
		btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.focus_mode = Control.FOCUS_NONE
		var idx_cap: int = i
		var txt_cap: String = EvaJsonUtil.get_str(opt, "text", "")
		var _c: int = btn.pressed.connect(
			func() -> void:
				_append_card("Выбор", txt_cap, EvaEditorTheme.PORT_COLOR_CHOICE)
				var _ok: bool = _runner.select_choice(idx_cap),
		)
		_actions_box.add_child(btn)

	_refresh_vars_table()
	active_node_changed.emit(_runner.state.current_episode_id, _runner.state.current_node_id)


func _on_command_requested(command_id: String, payload: Dictionary) -> void:
	var payload_str: String = JSON.stringify(payload)
	_append_card(
		"Команда: %s" % command_id,
		"Payload: %s" % payload_str,
		EvaEditorTheme.get_node_header_color(NodeDef.TYPE_COMMAND),
	)
	if _runner.get_waiting_mode() != NodeDef.TYPE_COMMAND:
		return

	_status_lbl.text = "Ожидание команды: %s" % command_id
	_clear_actions()
	_btn_next.disabled = true

	var cmd_def: CommandDef = _project.get_command(command_id) if _project != null else null
	if cmd_def != null and not cmd_def.mock_outputs.is_empty():
		for m: Dictionary in cmd_def.mock_outputs:
			var m_label: String = EvaJsonUtil.get_str(m, "label", "Выполнить")
			var m_vars: Dictionary = EvaJsonUtil.get_dict(m, "vars").duplicate(true)
			var btn: Button = Button.new()
			btn.text = "[Mock] %s" % m_label
			btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
			btn.focus_mode = Control.FOCUS_NONE
			var _cm: int = btn.pressed.connect(
				func() -> void:
					var _ok: bool = _runner.complete_command(m_vars),
			)
			_actions_box.add_child(btn)
	else:
		var btn_default: Button = Button.new()
		btn_default.text = "[Mock] Завершить команду (%s)" % command_id
		btn_default.focus_mode = Control.FOCUS_NONE
		var _cd: int = btn_default.pressed.connect(
			func() -> void:
				var _ok: bool = _runner.complete_command({ }),
		)
		_actions_box.add_child(btn_default)

	_refresh_vars_table()
	active_node_changed.emit(_runner.state.current_episode_id, _runner.state.current_node_id)


func _on_variable_changed(_var_id: String, _new_value: String) -> void:
	_refresh_vars_table()


func _on_episode_changed(episode_id: String) -> void:
	_append_card("Эпизод", "Загружен эпизод: %s" % episode_id, EvaEditorTheme.TEXT_OK)


func _on_scenario_finished() -> void:
	var err_msg: String = _runner.get_last_error()
	if err_msg.is_empty():
		_status_lbl.text = "Сценарий завершён."
	else:
		_status_lbl.text = "Сценарий завершён: %s" % err_msg
	_btn_next.disabled = true
	_clear_actions()
	_append_card(
		"Финал",
		"Конец сценария." if err_msg.is_empty() else "Завершено: %s" % err_msg,
		EvaEditorTheme.get_node_header_color(NodeDef.TYPE_END),
	)

	var restart_btn: Button = Button.new()
	restart_btn.text = "Пройти сначала"
	restart_btn.focus_mode = Control.FOCUS_NONE
	var _cr: int = restart_btn.pressed.connect(
		func() -> void:
			var _ok: bool = start_simulation(_active_episode_id),
	)
	_actions_box.add_child(restart_btn)
	_refresh_vars_table()
	active_node_changed.emit(_runner.state.current_episode_id, "")


func _on_step_back_pressed() -> void:
	if not _runner.can_step_back():
		return
	_append_card("Откат", "Возврат на предыдущий шаг.", EvaEditorTheme.TEXT_MUTED)
	var _ok: bool = _runner.step_back()
	_refresh_vars_table()


func _append_card(header: String, body: String, accent: Color) -> void:
	var card: PanelContainer = PanelContainer.new()
	var sb: StyleBoxFlat = EvaEditorTheme.make_flat_box(EvaEditorTheme.BG_CARD, accent, 1, 4, 8, 6)
	sb.border_width_left = 4
	card.add_theme_stylebox_override("panel", sb)

	var v: VBoxContainer = VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	card.add_child(v)

	var h_lbl: Label = Label.new()
	h_lbl.text = header
	h_lbl.add_theme_color_override("font_color", accent.lightened(0.25))
	v.add_child(h_lbl)

	var b_lbl: Label = Label.new()
	b_lbl.text = body
	b_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(b_lbl)

	_transcript_box.add_child(card)
	call_deferred("_scroll_transcript_to_bottom")


func _scroll_transcript_to_bottom() -> void:
	if _transcript_scroll == null:
		return
	var vbar: VScrollBar = _transcript_scroll.get_v_scroll_bar()
	if vbar != null:
		_transcript_scroll.scroll_vertical = ceili(vbar.max_value)


func _clear_transcript() -> void:
	for child: Node in _transcript_box.get_children():
		_transcript_box.remove_child(child)
		child.queue_free()


func _clear_actions() -> void:
	for child: Node in _actions_box.get_children():
		_actions_box.remove_child(child)
		child.queue_free()


func _refresh_vars_table() -> void:
	for child: Node in _vars_grid.get_children():
		_vars_grid.remove_child(child)
		child.queue_free()

	if _project == null:
		return

	_add_grid_cell("Имя", EvaEditorTheme.TEXT_MUTED)
	_add_grid_cell("Тип", EvaEditorTheme.TEXT_MUTED)
	_add_grid_cell("Значение", EvaEditorTheme.TEXT_MUTED)

	for vd: VarDef in _project.variables:
		_add_grid_cell(vd.id, EvaEditorTheme.TEXT_PRIMARY)
		_add_grid_cell(vd.var_type, EvaEditorTheme.TEXT_MUTED)
		var val_str: String = _runner.state.get_str(vd.id, vd.default_value)
		_add_grid_cell(val_str if not val_str.is_empty() else "(пусто)", EvaEditorTheme.TEXT_OK)


func _add_grid_cell(text: String, color: Color) -> void:
	var lbl: Label = Label.new()
	lbl.text = text
	lbl.add_theme_color_override("font_color", color)
	_vars_grid.add_child(lbl)
