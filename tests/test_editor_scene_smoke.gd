extends SceneTree

var _editor: EditorMain = null
var _phase: int = 0
var _passed: int = 0
var _failures: Array[String] = []


func _initialize() -> void:
	var packed: PackedScene = ResourceLoader.load("res://scenes/editor_main.tscn") as PackedScene
	if packed == null:
		printerr("EDITOR SMOKE FAILED: could not load res://scenes/editor_main.tscn")
		quit(1)
		return
	_editor = packed.instantiate() as EditorMain
	if _editor == null:
		printerr("EDITOR SMOKE FAILED: root is not EditorMain")
		quit(1)
		return
	root.add_child(_editor)


func _process(_delta: float) -> bool:
	if _phase == 0:
		if _editor == null or not _editor.is_node_ready():
			return false
		_run_assertions()
		_editor.queue_free()
		_editor = null
		_phase = 1
		return false
	if _phase == 1:
		_phase = 2
		return false

	if _failures.is_empty():
		print("EDITOR SMOKE PASSED: %d checks OK, 0 failures." % _passed)
		quit(0)
	else:
		printerr("EDITOR SMOKE FAILED: %d passed, %d failed:" % [_passed, _failures.size()])
		for msg: String in _failures:
			printerr("  - %s" % msg)
		quit(1)
	return true


func _expect(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
	else:
		_failures.append(label)


func _run_assertions() -> void:
	# 1. Demo sample auto-loaded into EditorMain
	var proj: StoryProject = _editor.get_project()
	_expect(proj != null, "Editor: project loaded on startup")
	if proj == null:
		return
	_expect(proj.project_name == "Cape Lighthouse", "Editor: demo 'Cape Lighthouse' loaded")

	# 2. GraphEdit rendered all nodes and connections
	var ep: EpisodeDef = proj.episodes[0]
	var graph: GraphEdit = _editor.get_graph_edit()
	_expect(graph != null, "Editor: GraphEdit exists")
	_expect(
		_editor.get_graph_node_count() == ep.nodes.size(),
		"Editor: %d GraphNodes rendered (got %d)"
		% [ep.nodes.size(), _editor.get_graph_node_count()],
	)
	var conns: Array[Dictionary] = graph.get_connection_list()
	_expect(
		conns.size() == ep.connections.size(),
		"Editor: %d connections rendered on GraphEdit (got %d)"
		% [ep.connections.size(), conns.size()],
	)

	# 3. Validation check
	var issues: Array[Dictionary] = _editor.run_validation(false)
	var err_count: int = EvaGraphValidator.count_by_severity(
		issues,
		EvaGraphValidator.SEVERITY_ERROR,
	)
	_expect(err_count == 0, "Editor: demo validates with 0 errors")

	# 4. Inspector focus on a SPEECH node and a CHOICE node
	_editor.focus_node("episode_01", "s1_open_01")
	_editor.focus_node("episode_01", "s1_reply")

	# 5. Live Simulator end-to-end check inside EditorMain (in-memory, no disk export)
	var sim: SimulatorPanel = _editor.get_simulator_panel()
	_expect(sim != null, "Editor: SimulatorPanel exists")
	var started: bool = sim.start_simulation("episode_01")
	_expect(started, "Simulator: started episode_01 in memory")

	var runner: EvaLiveRunner = sim.get_runner()
	_expect(
		runner.state.current_node_id == "s1_open_01",
		"Simulator: paused on first speech s1_open_01",
	)
	_expect(
		runner.get_mounted_episode_root() != null,
		"Simulator: mounted white Node tree in memory",
	)

	runner.advance() # s1_open_02
	_expect(runner.state.current_node_id == "s1_open_02", "Simulator: advance moved to s1_open_02")
	var backed: bool = runner.step_back()
	_expect(
		backed and runner.state.current_node_id == "s1_open_01",
		"Simulator: step_back restored s1_open_01",
	)

	# Play through choices and commands
	var safety: int = 0
	var reached_choice: bool = false
	var reached_lens_cmd: bool = false
	while not runner.is_finished() and safety < 120:
		safety += 1
		var mode: String = runner.get_waiting_mode()
		if mode == NodeDef.TYPE_SPEECH:
			runner.advance()
		elif mode == NodeDef.TYPE_CHOICE:
			reached_choice = true
			var _ok_c: bool = runner.select_choice(0)
		elif mode == NodeDef.TYPE_COMMAND:
			var cur_id: String = runner.state.current_node_id
			if cur_id.contains("lens"):
				reached_lens_cmd = true
				var _ok_lens: bool = runner.complete_command({ "beacon_lens": "cobalt" })
			elif cur_id.contains("polish"):
				var _ok_pl: bool = runner.complete_command({ "lamp_cleaned": 95 })
			else:
				var _ok_cmd: bool = runner.complete_command({ })
		else:
			break

	_expect(reached_choice, "Simulator: encountered CHOICE node")
	_expect(reached_lens_cmd, "Simulator: encountered select_lens COMMAND node")
	_expect(runner.is_finished(), "Simulator: completed full playthrough in memory")
	_expect(
		runner.state.get_str("beacon_lens", "") == "cobalt",
		"Simulator: ScenarioState captured beacon_lens == cobalt",
	)

	# 6. Verify ALL UI text glyphs exist in ThemeDB.fallback_font (no tofu boxes!)
	var missing_glyphs: Array[String] = []
	var font: Font = ThemeDB.fallback_font
	_check_glyphs_recursive(_editor, font, missing_glyphs)
	_expect(
		missing_glyphs.is_empty(),
		"Glyphs: all UI labels/buttons/tabs use valid fallback_font glyphs (missing: %s)"
		% ", ".join(PackedStringArray(missing_glyphs)),
	)

	# 7. M-07: Verify all action buttons have focus_mode == FOCUS_NONE
	var bad_focus_buttons: Array[String] = []
	_check_button_focus_recursive(_editor, bad_focus_buttons)
	_expect(
		bad_focus_buttons.is_empty(),
		"M-07: all UI buttons use FOCUS_NONE (violators: %s)"
		% ", ".join(PackedStringArray(bad_focus_buttons)),
	)

	# 8. M-02: Verify layout fits cleanly within 1280x720 without horizontal overflow
	_editor.apply_layout_for_size(Vector2(1280.0, 720.0))
	var min_size_1280: Vector2 = _editor.get_combined_minimum_size()
	_expect(
		min_size_1280.x <= 1280.0,
		"M-02: EditorMain minimum width %.1f fits inside 1280px" % min_size_1280.x,
	)
	_editor.apply_layout_for_size(Vector2(1600.0, 900.0))

	# 9. M-08: Verify invalid JSON in command mocks does NOT wipe existing mocks
	var left: LeftBrowserPanel = _editor.get_left_panel()
	var lens_cmd: CommandDef = proj.get_command("select_lens")
	var orig_mock_count: int = lens_cmd.mock_outputs.size() if lens_cmd != null else 0
	var bad_save_ok: bool = left.save_command_fields("select_lens", "desc", "{broken json")
	_expect(not bad_save_ok, "M-08: saving invalid mock JSON returns false")
	_expect(not left.get_cmd_error_text().is_empty(), "M-08: displays JSON error message")
	_expect(
		lens_cmd != null and lens_cmd.mock_outputs.size() == orig_mock_count
		and orig_mock_count == 4,
		"M-08: existing 4 mocks preserved after invalid JSON",
	)

	# 10. C-02: Renaming active episode ID keeps graph rendered and syncs EditorMain
	var renamed_ok: bool = left.save_episode_fields("ep_lighthouse", "Маяк (переименован)")
	_expect(renamed_ok, "C-02: LeftBrowserPanel renamed active episode to ep_lighthouse")
	_expect(
		_editor.get_active_episode_id() == "ep_lighthouse",
		"C-02: EditorMain synced _active_episode_id == ep_lighthouse",
	)
	_expect(
		_editor.get_graph_node_count() == ep.nodes.size(),
		"C-02: graph canvas kept all %d nodes after episode rename (got %d)"
		% [ep.nodes.size(), _editor.get_graph_node_count()],
	)

	# 11. M-09: Adding episodes after deleting a middle episode never duplicates IDs
	var ep_a: String = left.add_new_episode_from_fields("episode_02", "Ep 2")
	var ep_b: String = left.add_new_episode_from_fields("episode_03", "Ep 3")
	_expect(
		ep_a == "episode_02" and ep_b == "episode_03",
		"M-09: created episode_02 and episode_03",
	)
	proj.episodes.remove_at(1) # Delete middle episode_02
	var ep_c: String = left.add_new_episode_from_fields("", "")
	var ep_d: String = left.add_new_episode_from_fields("", "")
	var seen_ep_ids: Dictionary[String, bool] = { }
	var all_unique_eps: bool = true
	for item_ep: EpisodeDef in proj.episodes:
		if seen_ep_ids.has(item_ep.id):
			all_unique_eps = false
		seen_ep_ids[item_ep.id] = true
	_expect(
		all_unique_eps and ep_c != "episode_03" and ep_d != "episode_03" and ep_c != ep_d,
		"M-09: adding episodes after middle delete yields unique IDs (%s, %s)" % [ep_c, ep_d],
	)


func _check_button_focus_recursive(node: Node, violators: Array[String]) -> void:
	if node is FileDialog:
		return
	if node is GraphEdit:
		return
	if node is BaseButton:
		var btn: BaseButton = node as BaseButton
		if btn.focus_mode != Control.FOCUS_NONE:
			violators.append("%s(%s)" % [btn.get_class(), btn.name])
	for child: Node in node.get_children():
		_check_button_focus_recursive(child, violators)


func _check_glyphs_recursive(node: Node, font: Font, missing: Array[String]) -> void:
	if node is Label:
		_scan_text((node as Label).text, font, missing)
	elif node is Button:
		_scan_text((node as Button).text, font, missing)
	elif node is LineEdit:
		var le: LineEdit = node as LineEdit
		_scan_text(le.text, font, missing)
		_scan_text(le.placeholder_text, font, missing)
	elif node is GraphNode:
		_scan_text((node as GraphNode).title, font, missing)
	elif node is TabContainer:
		var tc: TabContainer = node as TabContainer
		for i: int in range(tc.get_tab_count()):
			_scan_text(tc.get_tab_title(i), font, missing)
	elif node is ItemList:
		var il: ItemList = node as ItemList
		for i: int in range(il.item_count):
			_scan_text(il.get_item_text(i), font, missing)

	for child: Node in node.get_children():
		_check_glyphs_recursive(child, font, missing)


func _scan_text(text: String, font: Font, missing: Array[String]) -> void:
	for i: int in range(text.length()):
		var ch: String = text[i]
		var code: int = ch.unicode_at(0)
		if code <= 32:
			continue
		if not font.has_char(code):
			var desc: String = "'%s'(U+%04X)" % [ch, code]
			if not missing.has(desc):
				missing.append(desc)
