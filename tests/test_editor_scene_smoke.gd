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
