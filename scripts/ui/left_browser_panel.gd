class_name LeftBrowserPanel
extends TabContainer

signal episode_selected(episode_id: String)
signal episode_renamed(old_id: String, new_id: String)
signal project_mutated()
signal issue_selected(episode_id: String, node_id: String)
signal status_message(msg: String)

var _project: StoryProject = null
var _active_episode_id: String = ""
var _issues: Array[Dictionary] = []

# Episodes tab
var _ep_list: ItemList = null
var _ep_id_edit: LineEdit = null
var _ep_title_edit: LineEdit = null
var _ep_error_lbl: Label = null

# Actors tab
var _actor_list: ItemList = null
var _actor_id_edit: LineEdit = null
var _actor_name_edit: LineEdit = null
var _actor_emos_edit: LineEdit = null
var _actor_color_edit: LineEdit = null

# Variables tab
var _var_list: ItemList = null
var _var_id_edit: LineEdit = null
var _var_type_opt: OptionButton = null
var _var_def_edit: LineEdit = null

# Commands tab
var _cmd_list: ItemList = null
var _cmd_id_edit: LineEdit = null
var _cmd_desc_edit: LineEdit = null
var _cmd_mocks_edit: TextEdit = null
var _cmd_error_lbl: Label = null

# Issues tab
var _issues_summary: Label = null
var _issues_list: ItemList = null


func _ready() -> void:
	custom_minimum_size = Vector2(230.0, 0.0)
	_build_episodes_tab()
	_build_actors_tab()
	_build_variables_tab()
	_build_commands_tab()
	_build_issues_tab()


func bind_project(project: StoryProject, active_ep_id: String) -> void:
	_project = project
	_active_episode_id = active_ep_id
	refresh_all()


func set_active_episode(episode_id: String) -> void:
	_active_episode_id = episode_id
	_refresh_episodes()


func set_issues(issues: Array[Dictionary]) -> void:
	_issues = issues
	_refresh_issues()


func show_issues_tab() -> void:
	current_tab = 4


func refresh_all() -> void:
	_refresh_episodes()
	_refresh_actors()
	_refresh_variables()
	_refresh_commands()
	_refresh_issues()


func save_episode_fields(new_id: String, new_title: String) -> bool:
	_ep_id_edit.text = new_id
	_ep_title_edit.text = new_title
	return _apply_save_episode()


func add_new_episode_from_fields(custom_id: String = "", custom_title: String = "") -> String:
	_ep_id_edit.text = custom_id
	_ep_title_edit.text = custom_title
	return _apply_add_episode()


func save_command_fields(cmd_id: String, desc: String, mocks_json: String) -> bool:
	_cmd_id_edit.text = cmd_id
	_cmd_desc_edit.text = desc
	_cmd_mocks_edit.text = mocks_json
	return _apply_save_cmd()


func get_cmd_error_text() -> String:
	return _cmd_error_lbl.text if _cmd_error_lbl != null else ""


func _make_action_button(label: String, callback: Callable) -> Button:
	var btn: Button = Button.new()
	btn.text = label
	btn.focus_mode = Control.FOCUS_NONE
	var _c: int = btn.pressed.connect(callback)
	return btn


func _build_episodes_tab() -> void:
	var box: VBoxContainer = VBoxContainer.new()
	box.name = "Эпизоды"
	add_child(box)

	_ep_list = ItemList.new()
	_ep_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var _c1: int = _ep_list.item_selected.connect(_on_ep_list_selected)
	box.add_child(_ep_list)

	_ep_id_edit = LineEdit.new()
	_ep_id_edit.placeholder_text = "ID эпизода (episode_02)"
	box.add_child(_ep_id_edit)

	_ep_title_edit = LineEdit.new()
	_ep_title_edit.placeholder_text = "Название эпизода"
	box.add_child(_ep_title_edit)

	_ep_error_lbl = Label.new()
	_ep_error_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_ep_error_lbl.add_theme_color_override("font_color", EvaEditorTheme.TEXT_ERROR)
	_ep_error_lbl.visible = false
	box.add_child(_ep_error_lbl)

	var row: HFlowContainer = HFlowContainer.new()
	row.add_child(
		_make_action_button(
			"+ Эпизод",
			func() -> void:
				var _id: String = _apply_add_episode(),
		)
	)
	row.add_child(
		_make_action_button(
			"Применить",
			func() -> void:
				var _ok: bool = _apply_save_episode(),
		)
	)
	row.add_child(_make_action_button("Удалить", _on_delete_episode))
	box.add_child(row)


func _build_actors_tab() -> void:
	var box: VBoxContainer = VBoxContainer.new()
	box.name = "Акторы"
	add_child(box)

	_actor_list = ItemList.new()
	_actor_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var _c1: int = _actor_list.item_selected.connect(_on_actor_selected)
	box.add_child(_actor_list)

	_actor_id_edit = LineEdit.new()
	_actor_id_edit.placeholder_text = "ID актора (guest_01)"
	box.add_child(_actor_id_edit)

	_actor_name_edit = LineEdit.new()
	_actor_name_edit.placeholder_text = "Имя актора"
	box.add_child(_actor_name_edit)

	_actor_emos_edit = LineEdit.new()
	_actor_emos_edit.placeholder_text = "Эмоции через запятую (warm, neutral)"
	box.add_child(_actor_emos_edit)

	_actor_color_edit = LineEdit.new()
	_actor_color_edit.placeholder_text = "Цвет (#7aa2c4)"
	box.add_child(_actor_color_edit)

	var row: HFlowContainer = HFlowContainer.new()
	row.add_child(_make_action_button("Сохранить", _on_save_actor))
	row.add_child(_make_action_button("Удалить", _on_delete_actor))
	box.add_child(row)


func _build_variables_tab() -> void:
	var box: VBoxContainer = VBoxContainer.new()
	box.name = "Переменные"
	add_child(box)

	_var_list = ItemList.new()
	_var_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var _c1: int = _var_list.item_selected.connect(_on_var_selected)
	box.add_child(_var_list)

	_var_id_edit = LineEdit.new()
	_var_id_edit.placeholder_text = "ID переменной"
	box.add_child(_var_id_edit)

	_var_type_opt = OptionButton.new()
	_var_type_opt.focus_mode = Control.FOCUS_NONE
	_var_type_opt.add_item(VarDef.TYPE_STRING)
	_var_type_opt.add_item(VarDef.TYPE_INT)
	_var_type_opt.add_item(VarDef.TYPE_BOOL)
	box.add_child(_var_type_opt)

	_var_def_edit = LineEdit.new()
	_var_def_edit.placeholder_text = "Значение по умолчанию"
	box.add_child(_var_def_edit)

	var row: HFlowContainer = HFlowContainer.new()
	row.add_child(_make_action_button("Сохранить", _on_save_var))
	row.add_child(_make_action_button("Удалить", _on_delete_var))
	box.add_child(row)


func _build_commands_tab() -> void:
	var box: VBoxContainer = VBoxContainer.new()
	box.name = "Команды"
	add_child(box)

	_cmd_list = ItemList.new()
	_cmd_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var _c1: int = _cmd_list.item_selected.connect(_on_cmd_selected)
	box.add_child(_cmd_list)

	_cmd_id_edit = LineEdit.new()
	_cmd_id_edit.placeholder_text = "ID команды (select_lens)"
	box.add_child(_cmd_id_edit)

	_cmd_desc_edit = LineEdit.new()
	_cmd_desc_edit.placeholder_text = "Описание команды"
	box.add_child(_cmd_desc_edit)

	var mock_lbl: Label = Label.new()
	mock_lbl.text = "Mock outputs (JSON массив):"
	box.add_child(mock_lbl)

	_cmd_mocks_edit = TextEdit.new()
	_cmd_mocks_edit.custom_minimum_size = Vector2(0.0, 95.0)
	_cmd_mocks_edit.placeholder_text = "[{\"label\": \"OK\", \"vars\": {}}]"
	box.add_child(_cmd_mocks_edit)

	_cmd_error_lbl = Label.new()
	_cmd_error_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_cmd_error_lbl.add_theme_color_override("font_color", EvaEditorTheme.TEXT_ERROR)
	_cmd_error_lbl.visible = false
	box.add_child(_cmd_error_lbl)

	var row: HFlowContainer = HFlowContainer.new()
	row.add_child(
		_make_action_button(
			"Сохранить",
			func() -> void:
				var _ok: bool = _apply_save_cmd(),
		)
	)
	row.add_child(_make_action_button("Удалить", _on_delete_cmd))
	box.add_child(row)


func _build_issues_tab() -> void:
	var box: VBoxContainer = VBoxContainer.new()
	box.name = "Ошибки"
	add_child(box)

	_issues_summary = Label.new()
	_issues_summary.text = "Нажмите «Проверить» для валидации."
	_issues_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_issues_summary)

	_issues_list = ItemList.new()
	_issues_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var _c1: int = _issues_list.item_selected.connect(_on_issue_clicked)
	box.add_child(_issues_list)


func _refresh_episodes() -> void:
	_ep_list.clear()
	if _project == null:
		return
	for i: int in range(_project.episodes.size()):
		var ep: EpisodeDef = _project.episodes[i]
		var idx: int = _ep_list.add_item("%s — %s (%d)" % [ep.id, ep.title, ep.nodes.size()])
		if ep.id == _active_episode_id:
			_ep_list.select(idx)
			_ep_id_edit.text = ep.id
			_ep_title_edit.text = ep.title


func _refresh_actors() -> void:
	_actor_list.clear()
	if _project == null:
		return
	for a: ActorDef in _project.actors:
		var _idx: int = _actor_list.add_item("%s (%s)" % [a.id, a.display_name])


func _refresh_variables() -> void:
	_var_list.clear()
	if _project == null:
		return
	for v: VarDef in _project.variables:
		var _idx: int = _var_list.add_item("%s : %s = %s" % [v.id, v.var_type, v.default_value])


func _refresh_commands() -> void:
	_cmd_list.clear()
	if _project == null:
		return
	for c: CommandDef in _project.commands:
		var _idx: int = _cmd_list.add_item("%s (%d mock)" % [c.id, c.mock_outputs.size()])


func _refresh_issues() -> void:
	_issues_list.clear()
	var err_count: int = EvaGraphValidator.count_by_severity(
		_issues,
		EvaGraphValidator.SEVERITY_ERROR,
	)
	var warn_count: int = EvaGraphValidator.count_by_severity(
		_issues,
		EvaGraphValidator.SEVERITY_WARNING,
	)
	_issues_summary.text = "Ошибок: %d | Предупреждений: %d" % [err_count, warn_count]
	if err_count > 0:
		_issues_summary.add_theme_color_override("font_color", EvaEditorTheme.TEXT_ERROR)
	elif warn_count > 0:
		_issues_summary.add_theme_color_override("font_color", EvaEditorTheme.TEXT_WARN)
	else:
		_issues_summary.add_theme_color_override("font_color", EvaEditorTheme.TEXT_OK)

	for item: Dictionary in _issues:
		var sev: String = EvaJsonUtil.get_str(item, "severity", "error")
		var tag: String = "[ОШИБКА]" if sev == EvaGraphValidator.SEVERITY_ERROR else "[ПРЕДУПР.]"
		var msg: String = EvaJsonUtil.get_str(item, "message", "")
		var idx: int = _issues_list.add_item("%s %s" % [tag, msg])
		var col: Color = (
			EvaEditorTheme.TEXT_ERROR
			if sev == EvaGraphValidator.SEVERITY_ERROR
			else EvaEditorTheme.TEXT_WARN
		)
		_issues_list.set_item_custom_fg_color(idx, col)


func _on_ep_list_selected(index: int) -> void:
	if _project == null or index < 0 or index >= _project.episodes.size():
		return
	var ep: EpisodeDef = _project.episodes[index]
	_active_episode_id = ep.id
	_ep_id_edit.text = ep.id
	_ep_title_edit.text = ep.title
	_ep_error_lbl.visible = false
	episode_selected.emit(ep.id)


func _apply_add_episode() -> String:
	if _project == null:
		return ""
	_ep_error_lbl.visible = false
	var requested_id: String = _ep_id_edit.text.strip_edges()
	var base_id: String = requested_id
	if (base_id.is_empty() or _project.has_episode(base_id) or not EpisodeDef.is_valid_id(base_id)):
		base_id = _project.generate_episode_id("episode")

	var title: String = _ep_title_edit.text.strip_edges()
	if (
		title.is_empty()
		or (
			_project.get_episode(_active_episode_id) != null
			and title == _project.get_episode(_active_episode_id).title
		)
	):
		title = "Эпизод %d" % (_project.episodes.size() + 1)

	var ep: EpisodeDef = EpisodeDef.create(base_id, title)
	var n_start: NodeDef = NodeDef.create("start", NodeDef.TYPE_START, Vector2(60.0, 160.0))
	var n_end: NodeDef = NodeDef.create("end_01", NodeDef.TYPE_END, Vector2(400.0, 160.0))
	ep.nodes.append(n_start)
	ep.nodes.append(n_end)
	var _c: bool = ep.add_connection("start", 0, "end_01", 0)
	_project.episodes.append(ep)
	_active_episode_id = ep.id
	_refresh_episodes()
	project_mutated.emit()
	episode_selected.emit(ep.id)
	return ep.id


func _apply_save_episode() -> bool:
	if _project == null:
		return false
	var ep: EpisodeDef = _project.get_episode(_active_episode_id)
	if ep == null:
		return false
	_ep_error_lbl.visible = false
	var old_id: String = ep.id
	var new_id: String = _ep_id_edit.text.strip_edges()
	var new_title: String = _ep_title_edit.text.strip_edges()
	var renamed: bool = false

	if new_id != old_id:
		if not EpisodeDef.is_valid_id(new_id):
			_ep_error_lbl.text = "ID эпизода: допустимы только A-Z, a-z, 0-9, _, -."
			_ep_error_lbl.visible = true
			status_message.emit(_ep_error_lbl.text)
			return false
		if _project.has_episode(new_id):
			_ep_error_lbl.text = "Эпизод с ID '%s' уже существует." % new_id
			_ep_error_lbl.visible = true
			status_message.emit(_ep_error_lbl.text)
			return false
		if _project.rename_episode(old_id, new_id):
			_active_episode_id = new_id
			renamed = true

	if not new_title.is_empty():
		ep.title = new_title

	_refresh_episodes()
	if renamed:
		episode_renamed.emit(old_id, new_id)
	project_mutated.emit()
	return true


func _on_delete_episode() -> void:
	if _project == null or _project.episodes.size() <= 1:
		return
	for i: int in range(_project.episodes.size()):
		if _project.episodes[i].id == _active_episode_id:
			_project.episodes.remove_at(i)
			break
	_active_episode_id = _project.episodes[0].id
	_refresh_episodes()
	project_mutated.emit()
	episode_selected.emit(_active_episode_id)


func _on_actor_selected(index: int) -> void:
	if _project == null or index < 0 or index >= _project.actors.size():
		return
	var a: ActorDef = _project.actors[index]
	_actor_id_edit.text = a.id
	_actor_name_edit.text = a.display_name
	_actor_emos_edit.text = ", ".join(PackedStringArray(a.emotions))
	_actor_color_edit.text = a.color


func _on_save_actor() -> void:
	if _project == null:
		return
	var aid: String = _actor_id_edit.text.strip_edges()
	if aid.is_empty():
		return
	var dname: String = _actor_name_edit.text.strip_edges()
	if dname.is_empty():
		dname = aid
	var emos: Array[String] = []
	for raw: String in _actor_emos_edit.text.split(","):
		var clean: String = raw.strip_edges()
		if not clean.is_empty() and not emos.has(clean):
			emos.append(clean)
	var col: String = _actor_color_edit.text.strip_edges()
	if col.is_empty():
		col = "#7aa2c4"

	var existing: ActorDef = _project.get_actor(aid)
	if existing != null:
		existing.display_name = dname
		existing.emotions = emos
		existing.color = col
	else:
		_project.actors.append(ActorDef.create(aid, dname, emos, col))
	_refresh_actors()
	project_mutated.emit()


func _on_delete_actor() -> void:
	if _project == null:
		return
	var aid: String = _actor_id_edit.text.strip_edges()
	for i: int in range(_project.actors.size() - 1, -1, -1):
		if _project.actors[i].id == aid:
			_project.actors.remove_at(i)
			break
	_refresh_actors()
	project_mutated.emit()


func _on_var_selected(index: int) -> void:
	if _project == null or index < 0 or index >= _project.variables.size():
		return
	var v: VarDef = _project.variables[index]
	_var_id_edit.text = v.id
	for i: int in range(_var_type_opt.item_count):
		if _var_type_opt.get_item_text(i) == v.var_type:
			_var_type_opt.select(i)
			break
	_var_def_edit.text = v.default_value


func _on_save_var() -> void:
	if _project == null:
		return
	var vid: String = _var_id_edit.text.strip_edges()
	if vid.is_empty():
		return
	var vtype: String = _var_type_opt.get_item_text(_var_type_opt.selected)
	var def_val: String = _var_def_edit.text.strip_edges()
	var existing: VarDef = _project.get_variable(vid)
	if existing != null:
		existing.var_type = vtype
		existing.default_value = def_val
	else:
		_project.variables.append(VarDef.create(vid, vtype, def_val))
	_refresh_variables()
	project_mutated.emit()


func _on_delete_var() -> void:
	if _project == null:
		return
	var vid: String = _var_id_edit.text.strip_edges()
	for i: int in range(_project.variables.size() - 1, -1, -1):
		if _project.variables[i].id == vid:
			_project.variables.remove_at(i)
			break
	_refresh_variables()
	project_mutated.emit()


func _on_cmd_selected(index: int) -> void:
	if _project == null or index < 0 or index >= _project.commands.size():
		return
	var c: CommandDef = _project.commands[index]
	_cmd_id_edit.text = c.id
	_cmd_desc_edit.text = c.description
	_cmd_mocks_edit.text = JSON.stringify(c.mock_outputs, "  ", true)
	_cmd_error_lbl.visible = false
	_cmd_error_lbl.text = ""


func _apply_save_cmd() -> bool:
	if _project == null:
		return false
	var cid: String = _cmd_id_edit.text.strip_edges()
	if cid.is_empty():
		return false
	var desc: String = _cmd_desc_edit.text.strip_edges()
	var mocks: Array[Dictionary] = []
	var raw_json: String = _cmd_mocks_edit.text.strip_edges()
	if not raw_json.is_empty():
		var parser: JSON = JSON.new()
		var parse_err: Error = parser.parse(raw_json)
		if parse_err != OK or typeof(parser.data) != TYPE_ARRAY:
			_cmd_error_lbl.text = (
				"Ошибка JSON в Mock outputs (строка %d): %s. Существующие моки сохранены."
				% [parser.get_error_line(), parser.get_error_message()]
			)
			_cmd_error_lbl.visible = true
			status_message.emit(_cmd_error_lbl.text)
			return false
		var arr: Array = parser.data
		for i: int in range(arr.size()):
			if typeof(arr[i]) != TYPE_DICTIONARY:
				_cmd_error_lbl.text = (
					"Ошибка Mock outputs: элемент #%d должен быть JSON-объектом." % (i + 1)
				)
				_cmd_error_lbl.visible = true
				status_message.emit(_cmd_error_lbl.text)
				return false
			var item_d: Dictionary = arr[i]
			mocks.append(item_d.duplicate(true))

	_cmd_error_lbl.visible = false
	_cmd_error_lbl.text = ""
	var existing: CommandDef = _project.get_command(cid)
	if existing != null:
		existing.description = desc
		existing.mock_outputs = mocks
	else:
		_project.commands.append(CommandDef.create(cid, desc, mocks))
	_refresh_commands()
	project_mutated.emit()
	return true


func _on_delete_cmd() -> void:
	if _project == null:
		return
	var cid: String = _cmd_id_edit.text.strip_edges()
	for i: int in range(_project.commands.size() - 1, -1, -1):
		if _project.commands[i].id == cid:
			_project.commands.remove_at(i)
			break
	_refresh_commands()
	project_mutated.emit()


func _on_issue_clicked(index: int) -> void:
	if index < 0 or index >= _issues.size():
		return
	var item: Dictionary = _issues[index]
	var ep_id: String = EvaJsonUtil.get_str(item, "episode_id", "")
	var node_id: String = EvaJsonUtil.get_str(item, "node_id", "")
	issue_selected.emit(ep_id, node_id)
