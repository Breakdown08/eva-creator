extends SceneTree

const DEMO_JSON_PATH: String = "res://samples/demo_story.story.json"
const EXPORT_BASE: String = "user://eva_test_export"
const EXPORT_SCENARIO_DIR: String = "user://eva_test_export/scenario"

var _passed: int = 0
var _failures: Array[String] = []
var _phase: int = 0
var _runner_node: Node = null


func _initialize() -> void:
	_run_integration_test()


func _process(_delta: float) -> bool:
	if _phase == 0:
		if _runner_node != null:
			_runner_node.queue_free()
			_runner_node = null
		_phase = 1
		return false
	if _phase == 1:
		_remove_dir_recursive(ProjectSettings.globalize_path(EXPORT_BASE))
		if _failures.is_empty():
			print("GENERATED RUNTIME TEST PASSED: %d checks OK, 0 failures." % _passed)
			quit(0)
		else:
			printerr(
				"GENERATED RUNTIME TEST FAILED: %d passed, %d failed:" % [_passed, _failures.size()]
			)
			for msg: String in _failures:
				printerr("  - %s" % msg)
			quit(1)
		return true
	return true


func _expect(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
	else:
		_failures.append(label)


func _run_integration_test() -> void:
	var proj: StoryProject = StoryProject.load_from_file(DEMO_JSON_PATH)
	_expect(proj != null, "Setup: loaded demo_story.story.json")
	if proj == null:
		return

	_remove_dir_recursive(ProjectSettings.globalize_path(EXPORT_BASE))
	var exp_res: Dictionary = ScenarioExporter.export_to_dir(proj, EXPORT_SCENARIO_DIR)
	_expect(
		EvaJsonUtil.get_bool(exp_res, "ok", false),
		"Export: generated scenario/ into user://eva_test_export/scenario/",
	)
	if not EvaJsonUtil.get_bool(exp_res, "ok", false):
		return

	# Verify manifest.json
	var manifest_path: String = EXPORT_SCENARIO_DIR + "/manifest.json"
	_expect(FileAccess.file_exists(manifest_path), "Export: manifest.json exists")
	var manifest_text: String = FileAccess.get_file_as_string(manifest_path)
	var manifest: Dictionary = EvaJsonUtil.parse_dict(manifest_text)
	_expect(
		EvaJsonUtil.get_str(manifest, "generator", "") == "eva-creator",
		"Manifest: generator == eva-creator",
	)
	_expect(
		EvaJsonUtil.get_int(manifest, "schema_version", 0) == 1,
		"Manifest: schema_version == 1",
	)

	# Verify strings.csv.import has importer="keep"
	var csv_imp_path: String = EXPORT_SCENARIO_DIR + "/l10n/strings.csv.import"
	_expect(FileAccess.file_exists(csv_imp_path), "Export: l10n/strings.csv.import exists")
	_expect(
		FileAccess.get_file_as_string(csv_imp_path).contains("importer=\"keep\""),
		"Export: strings.csv.import specifies importer=\"keep\"",
	)

	# Dynamically load generated scripts and verify 0 compile errors under warning=2
	var contract_script: GDScript = _load_gdscript(
		EXPORT_SCENARIO_DIR + "/contract/scenario_contract.gd"
	)
	var ep_script: GDScript = _load_gdscript(EXPORT_SCENARIO_DIR + "/episodes/ep_episode_01.gd")
	var runner_script: GDScript = _load_gdscript(
		EXPORT_SCENARIO_DIR + "/runtime/scenario_runner.gd"
	)

	_expect(
		contract_script != null and contract_script.can_instantiate(),
		"Compile: scenario_contract.gd compiled cleanly",
	)
	_expect(
		ep_script != null and ep_script.can_instantiate(),
		"Compile: ep_episode_01.gd compiled cleanly",
	)
	_expect(
		runner_script != null and runner_script.can_instantiate(),
		"Compile: scenario_runner.gd compiled cleanly",
	)
	if contract_script == null or ep_script == null or runner_script == null:
		return

	# Check contract mapping helpers
	var actor_enum_val: int = contract_script.call("actor_id_to_enum", "guest")
	_expect(actor_enum_val >= 0, "Contract: actor_id_to_enum('guest') >= 0")
	var actor_back: String = str(contract_script.call("actor_enum_to_id", actor_enum_val))
	_expect(actor_back == "guest", "Contract: actor_enum_to_id round-trips to 'guest'")
	var cmd_enum_val: int = contract_script.call("command_id_to_enum", "select_lens")
	_expect(cmd_enum_val >= 0, "Contract: command_id_to_enum('select_lens') >= 0")

	# Instantiate ScenarioRunner and mount in SceneTree
	var runner_obj: Object = runner_script.new()
	_expect(runner_obj is Node, "Runtime: ScenarioRunner extends Node")
	_runner_node = runner_obj as Node
	root.add_child(_runner_node)

	# Test strings.csv loading + RU/EN switching
	var csv_loaded: bool = _runner_node.call(
		"load_strings_csv",
		EXPORT_SCENARIO_DIR + "/l10n/strings.csv",
	)
	_expect(csv_loaded, "Runtime: load_strings_csv succeeds")

	var last_speech: Dictionary = { "actor": "", "emotion": "", "text": "", "line_id": "" }
	var last_choices: Array[Dictionary] = []
	var last_command: Dictionary = { "id": "", "payload": { } }
	var finished_flag: Array[bool] = [false]
	var ep_events: Array[String] = []

	var _c1: int = _runner_node.connect(
		"speech_shown",
		func(actor_id: String, emotion: String, text: String, line_id: String) -> void:
			last_speech["actor"] = actor_id
			last_speech["emotion"] = emotion
			last_speech["text"] = text
			last_speech["line_id"] = line_id,
	)
	var _c2: int = _runner_node.connect(
		"choices_offered",
		func(options: Array[Dictionary]) -> void:
			last_choices.clear()
			for o: Dictionary in options:
				last_choices.append(o),
	)
	var _c3: int = _runner_node.connect(
		"command_requested",
		func(command_id: String, payload: Dictionary) -> void:
			last_command["id"] = command_id
			last_command["payload"] = payload,
	)
	var _c4: int = _runner_node.connect(
		"episode_changed",
		func(ep_id: String) -> void:
			ep_events.append(ep_id),
	)
	var _c5: int = _runner_node.connect(
		"scenario_finished",
		func() -> void:
			finished_flag[0] = true,
	)

	# Start episode and verify mounted white Node hierarchy in SceneTree
	var started: bool = _runner_node.call("start", "episode_01")
	_expect(started, "Runtime: start('episode_01') succeeded")
	_expect(
		ep_events.size() == 1 and ep_events[0] == "episode_01",
		"Runtime: episode_changed emitted",
	)

	var ep_root_obj: Object = _runner_node.call("get_mounted_episode_root")
	_expect(ep_root_obj is Node, "Runtime: mounted episode root is a real Node")
	var ep_root: Node = ep_root_obj as Node
	_expect(
		ep_root.get_parent() == _runner_node,
		"Runtime: episode root is child of ScenarioRunner",
	)
	var expected_nodes: int = proj.episodes[0].nodes.size()
	_expect(
		ep_root.get_child_count() == expected_nodes,
		"Runtime: %d white Node children mounted in SceneTree (got %d)"
		% [expected_nodes, ep_root.get_child_count()],
	)

	# Check RU vs EN text switching on first speech node
	var ru_first: String = EvaJsonUtil.get_str(last_speech, "text", "")
	_expect(ru_first.contains("Вечерний туман"), "L10n: RU line loaded for s1_open_01")
	_runner_node.call("set_language", "en")
	var en_first: String = EvaJsonUtil.get_str(last_speech, "text", "")
	_expect(
		en_first.contains("Evening mist settles"),
		"L10n: EN line loaded from strings.csv for s1_open_01",
	)
	_runner_node.call("set_language", "ru")

	# Test step_back() and state serialization (to_dict / from_dict / clone)
	_runner_node.call("advance") # s1_open_02
	_expect(
		EvaJsonUtil.get_str(last_speech, "line_id", "") == "s1_open_02",
		"Advance: moved to s1_open_02",
	)
	var state_obj: Object = _runner_node.get("state")
	var saved_dict: Dictionary = state_obj.call("to_dict")
	var cloned_state: Object = state_obj.call("clone")
	var cloned_dict: Dictionary = cloned_state.call("to_dict")
	_expect(
		EvaJsonUtil.get_str(cloned_dict, "current_node_id", "") == "s1_open_02",
		"State: clone() preserved current_node_id",
	)
	var backed: bool = _runner_node.call("step_back")
	_expect(backed, "StepBack: step_back() returned true")
	_expect(
		EvaJsonUtil.get_str(last_speech, "line_id", "") == "s1_open_01",
		"StepBack: restored s1_open_01",
	)
	state_obj.call("from_dict", saved_dict)
	_expect(
		str(state_obj.get("current_node_id")) == "s1_open_02",
		"State: from_dict() restored s1_open_02",
	)

	# Exhaustively play ALL 2 x 4 x 3 = 24 branches of the Cape Lighthouse demo!
	var tones: Array[String] = ["calm", "curious"]
	var lenses: Array[String] = ["amber", "cobalt", "emerald", "ivory"]
	var log_actions: Array[String] = ["keep_in_desk", "archive_shelf", "pin_to_wall"]

	var branch_count: int = 0
	for tone_idx: int in range(tones.size()):
		for lens_idx: int in range(lenses.size()):
			for log_idx: int in range(log_actions.size()):
				var test_mid_lamp: bool = (branch_count % 2 == 0)
				var visited: Array[String] = _play_full_branch(
					_runner_node,
					tone_idx,
					lenses[lens_idx],
					log_idx,
					test_mid_lamp,
					last_speech,
					last_command,
					finished_flag,
				)
				var expected_reply_node: String = "s1_reply_a_01" if tone_idx == 0 else "s1_reply_b_01"
				var expected_lens_node: String = "s1_lens_b%d" % (lens_idx + 1)
				var expected_log_node: String = "s2_log_res_%d" % (log_idx + 1)
				var expected_ep_lens: String = "ep_lens_b%d" % (lens_idx + 1)
				var expected_ep_log: String = "ep_log_%d" % (log_idx + 1)

				var tag: String = "Branch %d (%s/%s/%s)" % [
					branch_count + 1,
					tones[tone_idx],
					lenses[lens_idx],
					log_actions[log_idx],
				]
				_expect(finished_flag[0], "%s: finished cleanly" % tag)
				_expect(visited.has(expected_reply_node), "%s: hit %s" % [tag, expected_reply_node])
				_expect(visited.has(expected_lens_node), "%s: hit %s" % [tag, expected_lens_node])
				_expect(visited.has(expected_log_node), "%s: hit %s" % [tag, expected_log_node])
				_expect(visited.has(expected_ep_lens), "%s: hit %s" % [tag, expected_ep_lens])
				_expect(visited.has(expected_ep_log), "%s: hit %s" % [tag, expected_ep_log])
				if test_mid_lamp:
					_expect(visited.has("s2_lamp_mid"), "%s: hit 50%% lamp mid-line" % tag)
				branch_count += 1

	_expect(branch_count == 24, "Exhaustive coverage: verified all 24 branches")

	# Test clean reset()
	_runner_node.call("reset")
	var post_reset_root: Object = _runner_node.call("get_mounted_episode_root")
	_expect(post_reset_root == null, "Reset: episode root unmounted cleanly")


func _play_full_branch(
	runner: Node,
	tone_idx: int,
	lens_id: String,
	log_idx: int,
	test_mid_lamp: bool,
	last_speech: Dictionary,
	last_command: Dictionary,
	finished_flag: Array[bool],
) -> Array[String]:
	finished_flag[0] = false
	var visited_lines: Array[String] = []
	var did_mid_lamp: bool = false
	var choice_step: int = 0

	var _ok: bool = runner.call("start", "episode_01")
	var safety: int = 0
	while not finished_flag[0] and safety < 200:
		safety += 1
		var mode: String = str(runner.call("get_waiting_mode"))
		if mode == "SPEECH":
			var lid: String = EvaJsonUtil.get_str(last_speech, "line_id", "")
			if not lid.is_empty():
				visited_lines.append(lid)
			runner.call("advance")
		elif mode == "CHOICE":
			var pick: int = tone_idx if choice_step == 0 else log_idx
			choice_step += 1
			var _sel: bool = runner.call("select_choice", pick)
		elif mode == "COMMAND":
			var cid: String = EvaJsonUtil.get_str(last_command, "id", "")
			if cid == "select_lens":
				var _cc: bool = runner.call("complete_command", { "beacon_lens": lens_id })
			elif cid == "polish_lamp":
				if test_mid_lamp and not did_mid_lamp:
					did_mid_lamp = true
					var _cm: bool = runner.call("complete_command", { "lamp_cleaned": 50 })
				else:
					var _cd: bool = runner.call("complete_command", { "lamp_cleaned": 95 })
			else:
				var _co: bool = runner.call("complete_command", { })
		else:
			break
	return visited_lines


func _load_gdscript(path: String) -> GDScript:
	var res: Resource = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	if res is GDScript:
		return res as GDScript
	return null


func _remove_dir_recursive(abs_dir: String) -> void:
	if not DirAccess.dir_exists_absolute(abs_dir):
		return
	var d: DirAccess = DirAccess.open(abs_dir)
	if d == null:
		return
	var _lb: Error = d.list_dir_begin()
	var item: String = d.get_next()
	while not item.is_empty():
		if item != "." and item != "..":
			var full: String = abs_dir.path_join(item)
			if d.current_is_dir():
				_remove_dir_recursive(full)
			else:
				var _rf: Error = DirAccess.remove_absolute(full)
		item = d.get_next()
	d.list_dir_end()
	var _rd: Error = DirAccess.remove_absolute(abs_dir)
