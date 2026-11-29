class_name EditorMain
extends Control

const SAMPLE_PROJECT_PATH: String = "res://samples/demo_story.story.json"

var _project: StoryProject = null
var _current_file_path: String = ""
var _active_episode_id: String = ""
var _selected_node_id: String = ""
var _sim_active_episode_id: String = ""
var _sim_active_node_id: String = ""
var _graph_nodes: Dictionary[String, EvaGraphNode] = { }

var _status_label: Label = null
var _lang_opt: OptionButton = null
var _left_panel: LeftBrowserPanel = null
var _graph_edit: GraphEdit = null
var _right_tabs: TabContainer = null
var _inspector_panel: NodeInspectorPanel = null
var _simulator_panel: SimulatorPanel = null

var _open_dialog: FileDialog = null
var _save_dialog: FileDialog = null
var _import_csv_dialog: FileDialog = null
var _export_dir_dialog: FileDialog = null


func _ready() -> void:
	theme = EvaEditorTheme.build_theme()
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_build_layout()
	_build_dialogs()

	if FileAccess.file_exists(SAMPLE_PROJECT_PATH):
		var _loaded: bool = load_sample_project()
	else:
		load_project(StoryProject.create_starter("New Story"), "")


func get_project() -> StoryProject:
	return _project


func get_graph_edit() -> GraphEdit:
	return _graph_edit


func get_graph_node_count() -> int:
	return _graph_nodes.size()


func get_simulator_panel() -> SimulatorPanel:
	return _simulator_panel


func get_left_panel() -> LeftBrowserPanel:
	return _left_panel


func get_inspector_panel() -> NodeInspectorPanel:
	return _inspector_panel


func load_sample_project() -> bool:
	var proj: StoryProject = StoryProject.load_from_file(SAMPLE_PROJECT_PATH)
	if proj == null:
		_set_status("Не удалось загрузить пример: %s" % SAMPLE_PROJECT_PATH)
		return false
	load_project(proj, SAMPLE_PROJECT_PATH)
	_set_status("Открыт пример: %s" % proj.project_name)
	return true


func load_project(project: StoryProject, file_path: String) -> void:
	_project = project
	_current_file_path = file_path
	_selected_node_id = ""
	_sim_active_episode_id = ""
	_sim_active_node_id = ""
	if _project != null and not _project.episodes.is_empty():
		_active_episode_id = _project.episodes[0].id
	else:
		_active_episode_id = ""

	_left_panel.bind_project(_project, _active_episode_id)
	_simulator_panel.bind_project(_project)
	_rebuild_graph()
	_inspector_panel.inspect_node(_project, _get_active_episode(), null)
	var _issues: Array[Dictionary] = run_validation(false)


func run_validation(switch_tab: bool = true) -> Array[Dictionary]:
	var issues: Array[Dictionary] = EvaGraphValidator.validate_project(_project)
	_left_panel.set_issues(issues)
	var errs: int = EvaGraphValidator.count_by_severity(issues, EvaGraphValidator.SEVERITY_ERROR)
	var warns: int = EvaGraphValidator.count_by_severity(issues, EvaGraphValidator.SEVERITY_WARNING)
	_set_status("Проверка: ошибок %d, предупреждений %d" % [errs, warns])
	if switch_tab:
		_left_panel.show_issues_tab()
	return issues


func export_scenario_to(target_dir: String) -> Dictionary:
	var res: Dictionary = ScenarioExporter.export_to_dir(_project, target_dir)
	if EvaJsonUtil.get_bool(res, "ok", false):
		var files_arr: Array[String] = EvaJsonUtil.get_str_array(res, "files")
		_set_status("Экспорт завершён (%d файлов): %s" % [files_arr.size(), target_dir])
	else:
		_set_status("Ошибка экспорта: %s" % EvaJsonUtil.get_str(res, "error", "неизвестно"))
	return res


func focus_node(episode_id: String, node_id: String) -> void:
	if not episode_id.is_empty() and episode_id != _active_episode_id:
		_active_episode_id = episode_id
		_left_panel.set_active_episode(episode_id)
		_rebuild_graph()
	if node_id.is_empty() or not _graph_nodes.has(node_id):
		return
	var gnode: EvaGraphNode = _graph_nodes[node_id]
	if gnode == null:
		return
	_select_graph_node(node_id)
	var center_offset: Vector2 = gnode.position_offset * _graph_edit.zoom - (
		_graph_edit.size * 0.35
	)
	_graph_edit.scroll_offset = center_offset


func _build_layout() -> void:
	var bg: ColorRect = ColorRect.new()
	bg.color = EvaEditorTheme.BG_DARK
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var root_vbox: VBoxContainer = VBoxContainer.new()
	root_vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	root_vbox.add_theme_constant_override("separation", 4)
	add_child(root_vbox)

	# 1. Top Toolbar
	var top_panel: PanelContainer = PanelContainer.new()
	var top_bar: HBoxContainer = HBoxContainer.new()
	top_bar.add_theme_constant_override("separation", 6)
	top_panel.add_child(top_bar)
	root_vbox.add_child(top_panel)

	_add_toolbar_button(top_bar, "Новый", _on_new_project)
	_add_toolbar_button(
		top_bar,
		"Открыть",
		func() -> void:
			_open_dialog.popup_centered_ratio(0.6),
	)
	_add_toolbar_button(top_bar, "Сохранить", _on_save_pressed)
	_add_toolbar_button(
		top_bar,
		"Открыть демо",
		func() -> void:
			var _ok: bool = load_sample_project(),
	)
	_add_toolbar_button(
		top_bar,
		"Импорт CSV",
		func() -> void:
			_import_csv_dialog.popup_centered_ratio(0.6),
	)

	var sep1: VSeparator = VSeparator.new()
	top_bar.add_child(sep1)

	_add_toolbar_button(
		top_bar,
		"Проверить",
		func() -> void:
			var _i: Array[Dictionary] = run_validation(true),
	)
	_add_toolbar_button(top_bar, "Симулятор", _on_open_simulator_pressed)
	_add_toolbar_button(
		top_bar,
		"Экспорт scenario/",
		func() -> void:
			_export_dir_dialog.popup_centered_ratio(0.6),
	)

	var sep2: VSeparator = VSeparator.new()
	top_bar.add_child(sep2)

	var lang_lbl: Label = Label.new()
	lang_lbl.text = "Язык:"
	top_bar.add_child(lang_lbl)

	_lang_opt = OptionButton.new()
	_lang_opt.add_item("RU")
	_lang_opt.add_item("EN")
	var _clang: int = _lang_opt.item_selected.connect(_on_language_selected)
	top_bar.add_child(_lang_opt)

	_status_label = Label.new()
	_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_status_label.clip_text = true
	_status_label.add_theme_color_override("font_color", EvaEditorTheme.TEXT_MUTED)
	_status_label.text = "Eva Creator v0.1"
	top_bar.add_child(_status_label)

	# 2. Main 3-column workspace
	var outer_split: HSplitContainer = HSplitContainer.new()
	outer_split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer_split.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	outer_split.split_offset = 290
	root_vbox.add_child(outer_split)

	_left_panel = LeftBrowserPanel.new()
	var _cep: int = _left_panel.episode_selected.connect(_on_episode_selected)
	var _cmut: int = _left_panel.project_mutated.connect(_on_project_mutated)
	var _ciss: int = _left_panel.issue_selected.connect(focus_node)
	outer_split.add_child(_left_panel)

	var inner_split: HSplitContainer = HSplitContainer.new()
	inner_split.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inner_split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	inner_split.split_offset = 860
	outer_split.add_child(inner_split)

	# Center column: Quick-add toolbar + GraphEdit
	var center_vbox: VBoxContainer = VBoxContainer.new()
	center_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center_vbox.add_theme_constant_override("separation", 4)
	inner_split.add_child(center_vbox)

	var add_bar_panel: PanelContainer = PanelContainer.new()
	var add_bar: HBoxContainer = HBoxContainer.new()
	add_bar.add_theme_constant_override("separation", 5)
	add_bar_panel.add_child(add_bar)
	center_vbox.add_child(add_bar_panel)

	_add_toolbar_button(
		add_bar,
		"+ Старт",
		func() -> void:
			_add_new_node(NodeDef.TYPE_START),
	)
	_add_toolbar_button(
		add_bar,
		"+ Реплика",
		func() -> void:
			_add_new_node(NodeDef.TYPE_SPEECH),
	)
	_add_toolbar_button(
		add_bar,
		"+ Выбор",
		func() -> void:
			_add_new_node(NodeDef.TYPE_CHOICE),
	)
	_add_toolbar_button(
		add_bar,
		"+ Ветка",
		func() -> void:
			_add_new_node(NodeDef.TYPE_BRANCH),
	)
	_add_toolbar_button(
		add_bar,
		"+ Перем.",
		func() -> void:
			_add_new_node(NodeDef.TYPE_SET_VAR),
	)
	_add_toolbar_button(
		add_bar,
		"+ Команда",
		func() -> void:
			_add_new_node(NodeDef.TYPE_COMMAND),
	)
	_add_toolbar_button(
		add_bar,
		"+ Конец",
		func() -> void:
			_add_new_node(NodeDef.TYPE_END),
	)

	var sep3: VSeparator = VSeparator.new()
	add_bar.add_child(sep3)

	_add_toolbar_button(add_bar, "Удалить узел", _on_delete_selected_node)
	_add_toolbar_button(add_bar, "Автораскладка", _on_auto_layout_pressed)

	_graph_edit = GraphEdit.new()
	_graph_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_graph_edit.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_graph_edit.right_disconnects = true
	_graph_edit.snapping_enabled = true
	_graph_edit.snapping_distance = 20
	_graph_edit.minimap_enabled = true
	var _cg1: int = _graph_edit.connection_request.connect(_on_connection_request)
	var _cg2: int = _graph_edit.disconnection_request.connect(_on_disconnection_request)
	var _cg3: int = _graph_edit.delete_nodes_request.connect(_on_delete_nodes_request)
	var _cg4: int = _graph_edit.node_selected.connect(_on_graph_node_selected)
	var _cg5: int = _graph_edit.node_deselected.connect(_on_graph_node_deselected)
	center_vbox.add_child(_graph_edit)

	# Right column: Inspector + Simulator tabs
	_right_tabs = TabContainer.new()
	_right_tabs.custom_minimum_size = Vector2(390.0, 0.0)
	_right_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	inner_split.add_child(_right_tabs)

	_inspector_panel = NodeInspectorPanel.new()
	var _ci1: int = _inspector_panel.node_modified.connect(_on_node_modified)
	var _ci2: int = _inspector_panel.node_renamed.connect(_on_node_renamed)
	_right_tabs.add_child(_inspector_panel)

	_simulator_panel = SimulatorPanel.new()
	var _cs1: int = _simulator_panel.active_node_changed.connect(_on_sim_active_node_changed)
	_right_tabs.add_child(_simulator_panel)


func _build_dialogs() -> void:
	_open_dialog = FileDialog.new()
	_open_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_open_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_open_dialog.filters = PackedStringArray(["*.story.json ; Story Project JSON"])
	_open_dialog.title = "Открыть проект сценария"
	var _c1: int = _open_dialog.file_selected.connect(_on_open_file_selected)
	add_child(_open_dialog)

	_save_dialog = FileDialog.new()
	_save_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	_save_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_save_dialog.filters = PackedStringArray(["*.story.json ; Story Project JSON"])
	_save_dialog.title = "Сохранить проект сценария"
	var _c2: int = _save_dialog.file_selected.connect(_on_save_file_selected)
	add_child(_save_dialog)

	_import_csv_dialog = FileDialog.new()
	_import_csv_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_import_csv_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_import_csv_dialog.filters = PackedStringArray(["*.csv ; CSV Scenario"])
	_import_csv_dialog.title = "Импорт сценария из CSV"
	var _c3: int = _import_csv_dialog.file_selected.connect(_on_import_csv_selected)
	add_child(_import_csv_dialog)

	_export_dir_dialog = FileDialog.new()
	_export_dir_dialog.file_mode = FileDialog.FILE_MODE_OPEN_DIR
	_export_dir_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_export_dir_dialog.title = "Выбрать папку для экспорта scenario/"
	var _c4: int = _export_dir_dialog.dir_selected.connect(_on_export_dir_selected)
	add_child(_export_dir_dialog)


func _add_toolbar_button(parent: Control, label: String, callback: Callable) -> void:
	var btn: Button = Button.new()
	btn.text = label
	var _c: int = btn.pressed.connect(callback)
	parent.add_child(btn)


func _get_active_episode() -> EpisodeDef:
	if _project == null:
		return null
	return _project.get_episode(_active_episode_id)


func _rebuild_graph() -> void:
	_graph_edit.clear_connections()
	for child: Node in _graph_edit.get_children():
		if child is EvaGraphNode:
			_graph_edit.remove_child(child)
			child.queue_free()
	_graph_nodes.clear()

	var ep: EpisodeDef = _get_active_episode()
	if ep == null:
		return

	for nd: NodeDef in ep.nodes:
		var gnode: EvaGraphNode = EvaGraphNode.new()
		gnode.setup_from_def(nd, _project)
		var is_sim_here: bool = (ep.id == _sim_active_episode_id and nd.id == _sim_active_node_id)
		gnode.set_sim_active(is_sim_here)
		var nd_ref: NodeDef = nd
		var gnode_ref: EvaGraphNode = gnode
		var _cp: int = gnode.position_offset_changed.connect(
			func() -> void:
				nd_ref.position = gnode_ref.position_offset,
		)
		_graph_edit.add_child(gnode)
		_graph_nodes[nd.id] = gnode

	for conn: ConnectionDef in ep.connections:
		if _graph_nodes.has(conn.from_node) and _graph_nodes.has(conn.to_node):
			var _err: Error = _graph_edit.connect_node(
				StringName(conn.from_node),
				conn.from_port,
				StringName(conn.to_node),
				conn.to_port,
			)


func _select_graph_node(node_id: String) -> void:
	_selected_node_id = node_id
	for key_str: String in _graph_nodes.keys():
		var gn: EvaGraphNode = _graph_nodes[key_str]
		gn.selected = (key_str == node_id)
	var ep: EpisodeDef = _get_active_episode()
	var nd: NodeDef = ep.get_node_by_id(node_id) if ep != null else null
	_inspector_panel.inspect_node(_project, ep, nd)


func _add_new_node(node_type: String) -> void:
	var ep: EpisodeDef = _get_active_episode()
	if ep == null:
		return
	var prefix: String = node_type.to_lower()
	var nid: String = ep.generate_node_id(prefix)
	var pos: Vector2 = (_graph_edit.scroll_offset + Vector2(220.0, 180.0)) / maxf(
		_graph_edit.zoom,
		0.25,
	)
	var nd: NodeDef = NodeDef.create(nid, node_type, pos)
	match node_type:
		NodeDef.TYPE_SPEECH:
			if not _project.actors.is_empty():
				nd.actor_id = _project.actors[0].id
			nd.text_ru = "Новая реплика."
			nd.text_en = "New line."
		NodeDef.TYPE_CHOICE:
			nd.choices.append(
				{ "id": "opt_1", "text_ru": "Вариант 1", "text_en": "Option 1", "condition": "" }
			)
			nd.choices.append(
				{ "id": "opt_2", "text_ru": "Вариант 2", "text_en": "Option 2", "condition": "" }
			)
		NodeDef.TYPE_BRANCH:
			var first_var: String = _project.variables[0].id if not _project.variables.is_empty() else "flag"
			nd.branches.append({ "label": "Условие 1", "condition": "%s == true" % first_var })
		NodeDef.TYPE_SET_VAR:
			if not _project.variables.is_empty():
				nd.var_id = _project.variables[0].id
		NodeDef.TYPE_COMMAND:
			if not _project.commands.is_empty():
				nd.command_id = _project.commands[0].id
		_:
			pass

	ep.nodes.append(nd)
	_rebuild_graph()
	_select_graph_node(nd.id)
	_left_panel.refresh_all()
	_set_status("Добавлен узел: %s" % nd.id)


func _set_status(msg: String) -> void:
	if _status_label != null:
		_status_label.text = msg


func _on_new_project() -> void:
	load_project(StoryProject.create_starter("New Story"), "")
	_set_status("Создан новый проект.")


func _on_save_pressed() -> void:
	if _project == null:
		return
	if _current_file_path.is_empty() or _current_file_path.begins_with("res://"):
		_save_dialog.popup_centered_ratio(0.6)
		return
	var err: Error = _project.save_to_file(_current_file_path)
	if err == OK:
		_set_status("Сохранено: %s" % _current_file_path)
	else:
		_set_status("Ошибка сохранения (%d)" % err)


func _on_open_file_selected(path: String) -> void:
	var proj: StoryProject = StoryProject.load_from_file(path)
	if proj == null:
		_set_status("Ошибка чтения файла: %s" % path)
		return
	load_project(proj, path)
	_set_status("Открыт проект: %s" % path)


func _on_save_file_selected(path: String) -> void:
	if _project == null:
		return
	var target: String = path if path.ends_with(".story.json") else "%s.story.json" % path
	var err: Error = _project.save_to_file(target)
	if err == OK:
		_current_file_path = target
		_set_status("Сохранено: %s" % target)
	else:
		_set_status("Ошибка сохранения: %s" % target)


func _on_import_csv_selected(path: String) -> void:
	var proj: StoryProject = CsvEpisodeImporter.import_from_file(path)
	if proj == null:
		_set_status("Ошибка импорта CSV: %s" % path)
		return
	load_project(proj, "")
	_set_status("Импортирован CSV: %s" % path)


func _on_export_dir_selected(dir_path: String) -> void:
	var target_dir: String = dir_path.path_join("scenario")
	var _res: Dictionary = export_scenario_to(target_dir)


func _on_open_simulator_pressed() -> void:
	_right_tabs.current_tab = 1
	var _ok: bool = _simulator_panel.start_simulation(_active_episode_id)


func _on_language_selected(index: int) -> void:
	var lang: String = "en" if index == 1 else "ru"
	_simulator_panel.set_language(lang)
	_set_status("Язык симуляции: %s" % lang.to_upper())


func _on_episode_selected(episode_id: String) -> void:
	_active_episode_id = episode_id
	_selected_node_id = ""
	_rebuild_graph()
	_inspector_panel.inspect_node(_project, _get_active_episode(), null)


func _on_project_mutated() -> void:
	_rebuild_graph()
	var ep: EpisodeDef = _get_active_episode()
	var nd: NodeDef = ep.get_node_by_id(_selected_node_id) if ep != null else null
	_inspector_panel.inspect_node(_project, ep, nd)
	_simulator_panel.bind_project(_project)


func _on_connection_request(
	from_node: StringName,
	from_port: int,
	to_node: StringName,
	to_port: int,
) -> void:
	var ep: EpisodeDef = _get_active_episode()
	if ep == null:
		return
	if ep.add_connection(String(from_node), from_port, String(to_node), to_port):
		_rebuild_graph()


func _on_disconnection_request(
	from_node: StringName,
	from_port: int,
	to_node: StringName,
	to_port: int,
) -> void:
	var ep: EpisodeDef = _get_active_episode()
	if ep == null:
		return
	if ep.remove_connection(String(from_node), from_port, String(to_node), to_port):
		_rebuild_graph()


func _on_delete_nodes_request(nodes: Array[StringName]) -> void:
	var ep: EpisodeDef = _get_active_episode()
	if ep == null:
		return
	for n_name: StringName in nodes:
		var _removed: bool = ep.remove_node(String(n_name))
	_selected_node_id = ""
	_rebuild_graph()
	_inspector_panel.inspect_node(_project, ep, null)
	_left_panel.refresh_all()


func _on_delete_selected_node() -> void:
	if _selected_node_id.is_empty():
		return
	var ep: EpisodeDef = _get_active_episode()
	if ep == null:
		return
	var _removed: bool = ep.remove_node(_selected_node_id)
	_selected_node_id = ""
	_rebuild_graph()
	_inspector_panel.inspect_node(_project, ep, null)
	_left_panel.refresh_all()


func _on_auto_layout_pressed() -> void:
	var ep: EpisodeDef = _get_active_episode()
	if ep == null:
		return
	EvaGraphLayout.auto_layout_episode(ep)
	_rebuild_graph()
	_set_status("Автораскладка выполнена для %s" % ep.id)


func _on_graph_node_selected(node: Node) -> void:
	if not (node is EvaGraphNode):
		return
	var gnode: EvaGraphNode = node as EvaGraphNode
	_selected_node_id = gnode.node_def_id
	var ep: EpisodeDef = _get_active_episode()
	var nd: NodeDef = ep.get_node_by_id(_selected_node_id) if ep != null else null
	_inspector_panel.inspect_node(_project, ep, nd)


func _on_graph_node_deselected(_node: Node) -> void:
	pass


func _on_node_modified(node_id: String) -> void:
	var ep: EpisodeDef = _get_active_episode()
	if ep == null:
		return
	var nd: NodeDef = ep.get_node_by_id(node_id)
	if nd == null:
		return
	_rebuild_graph()
	if _graph_nodes.has(node_id):
		var gn: EvaGraphNode = _graph_nodes[node_id]
		gn.selected = true


func _on_node_renamed(old_id: String, new_id: String) -> void:
	if _selected_node_id == old_id:
		_selected_node_id = new_id
	_rebuild_graph()
	_select_graph_node(new_id)


func _on_sim_active_node_changed(episode_id: String, node_id: String) -> void:
	_sim_active_episode_id = episode_id
	_sim_active_node_id = node_id
	if not episode_id.is_empty() and episode_id != _active_episode_id:
		_active_episode_id = episode_id
		_left_panel.set_active_episode(episode_id)
		_rebuild_graph()
		return
	for key_str: String in _graph_nodes.keys():
		var gn: EvaGraphNode = _graph_nodes[key_str]
		gn.set_sim_active(key_str == node_id and _active_episode_id == episode_id)
