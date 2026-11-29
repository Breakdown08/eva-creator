extends SceneTree

const DEMO_CSV_PATH: String = "res://samples/demo_story.csv"
const DEMO_JSON_PATH: String = "res://samples/demo_story.story.json"

var _passed: int = 0
var _failures: Array[String] = []


func _initialize() -> void:
	_test_project_serialization()
	_test_validator_all_rules()
	_test_csv_importer_demo_story()
	_test_csv_importer_flat_table_inference()
	_test_deterministic_export()

	if _failures.is_empty():
		print("UNIT SUITE PASSED: %d checks OK, 0 failures." % _passed)
		quit(0)
	else:
		printerr("UNIT SUITE FAILED: %d passed, %d failed:" % [_passed, _failures.size()])
		for msg: String in _failures:
			printerr("  - %s" % msg)
		quit(1)


func _expect(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
	else:
		_failures.append(label)


func _has_issue_code(issues: Array[Dictionary], code: String, severity: String = "") -> bool:
	for item: Dictionary in issues:
		if EvaJsonUtil.get_str(item, "code", "") == code:
			if severity.is_empty() or EvaJsonUtil.get_str(item, "severity", "") == severity:
				return true
	return false


func _test_project_serialization() -> void:
	var proj: StoryProject = StoryProject.create_starter("Unit Test Story")
	proj.variables.append(VarDef.create("score", VarDef.TYPE_INT, "10"))
	proj.variables.append(VarDef.create("flag_done", VarDef.TYPE_BOOL, "false"))
	proj.commands.append(
		CommandDef.create(
			"ping",
			"Ping command",
			[{ "label": "OK", "vars": { "flag_done": true } }],
		)
	)

	var json_a: String = proj.to_json_string()
	var loaded: StoryProject = StoryProject.from_json_string(json_a)
	_expect(loaded != null, "Serialization: from_json_string succeeds")
	if loaded == null:
		return
	_expect(
		loaded.schema_version == StoryProject.SCHEMA_VERSION,
		"Serialization: schema_version == 1",
	)
	_expect(loaded.project_name == "Unit Test Story", "Serialization: project_name preserved")
	_expect(loaded.actors.size() == 2, "Serialization: actors preserved")
	_expect(loaded.variables.size() == 2, "Serialization: variables preserved")
	_expect(loaded.commands.size() == 1, "Serialization: commands preserved")
	_expect(loaded.episodes.size() == 1, "Serialization: episodes preserved")
	_expect(loaded.to_json_string() == json_a, "Serialization: deterministic JSON round-trip")

	# Malformed JSON must return null without engine ERR_PRINT
	var bad: StoryProject = StoryProject.from_json_string("{broken json!!!")
	_expect(bad == null, "Serialization: malformed JSON returns null safely")


func _test_validator_all_rules() -> void:
	# 1. Valid starter has 0 errors and 0 warnings
	var clean: StoryProject = StoryProject.create_starter("Clean")
	var clean_issues: Array[Dictionary] = EvaGraphValidator.validate_project(clean)
	_expect(clean_issues.is_empty(), "Validator: starter project has 0 issues")

	# 2. Missing START
	var p_nostart: StoryProject = StoryProject.create_starter("NoStart")
	var _rm_s: bool = p_nostart.episodes[0].remove_node("start")
	var i_nostart: Array[Dictionary] = EvaGraphValidator.validate_project(p_nostart)
	_expect(
		_has_issue_code(i_nostart, "MISSING_START", "error"),
		"Validator: detects MISSING_START",
	)

	# 3. Multiple START + unreachable + dead end + empty speech + unknown refs + length warnings
	var p: StoryProject = StoryProject.create_starter("Broken")
	var ep: EpisodeDef = p.episodes[0]

	var extra_start: NodeDef = NodeDef.create("start_2", NodeDef.TYPE_START)
	ep.nodes.append(extra_start)

	var orphan: NodeDef = NodeDef.create("orphan_speech", NodeDef.TYPE_SPEECH)
	orphan.actor_id = "ghost_actor"
	orphan.text_ru = ""
	ep.nodes.append(orphan)

	var bad_emo: NodeDef = NodeDef.create("bad_emo_speech", NodeDef.TYPE_SPEECH)
	bad_emo.actor_id = "hero"
	bad_emo.emotion = "furious"
	bad_emo.text_ru = "A".repeat(210)
	ep.nodes.append(bad_emo)

	var bad_choice: NodeDef = NodeDef.create("bad_choice", NodeDef.TYPE_CHOICE)
	bad_choice.choices.append({ "id": "c1", "text_ru": "", "text_en": "", "condition": "" })
	bad_choice.choices.append(
		{ "id": "c2", "text_ru": "Б".repeat(65), "text_en": "", "condition": "" }
	)
	ep.nodes.append(bad_choice)

	var bad_branch: NodeDef = NodeDef.create("bad_branch", NodeDef.TYPE_BRANCH)
	bad_branch.branches.append({ "label": "x", "condition": "unknown_var == 1" })
	ep.nodes.append(bad_branch)

	var bad_set: NodeDef = NodeDef.create("bad_set", NodeDef.TYPE_SET_VAR)
	bad_set.var_id = "missing_var"
	bad_set.op = "="
	bad_set.value = "1"
	ep.nodes.append(bad_set)

	var bad_cmd: NodeDef = NodeDef.create("bad_cmd", NodeDef.TYPE_COMMAND)
	bad_cmd.command_id = "missing_cmd"
	bad_cmd.payload_json = "{not valid json"
	ep.nodes.append(bad_cmd)

	var bad_end: NodeDef = NodeDef.create("bad_end", NodeDef.TYPE_END)
	bad_end.next_episode_id = "episode_99"
	ep.nodes.append(bad_end)

	var _c1: bool = ep.add_connection("intro_01", 0, "bad_emo_speech", 0)
	var _c2: bool = ep.add_connection("bad_emo_speech", 0, "bad_choice", 0)
	var _c3: bool = ep.add_connection("bad_choice", 0, "bad_branch", 0)
	var _c4: bool = ep.add_connection("bad_branch", 0, "bad_set", 0)
	var _c5: bool = ep.add_connection("bad_set", 0, "bad_cmd", 0)
	var _c6: bool = ep.add_connection("bad_cmd", 0, "bad_end", 0)

	var issues: Array[Dictionary] = EvaGraphValidator.validate_project(p)
	_expect(_has_issue_code(issues, "MULTIPLE_START", "error"), "Validator: detects MULTIPLE_START")
	_expect(
		_has_issue_code(issues, "UNREACHABLE_NODE", "error"),
		"Validator: detects UNREACHABLE_NODE",
	)
	_expect(_has_issue_code(issues, "DEAD_END", "error"), "Validator: detects DEAD_END")
	_expect(
		_has_issue_code(issues, "UNCONNECTED_PORT", "error"),
		"Validator: detects UNCONNECTED_PORT",
	)
	_expect(
		_has_issue_code(issues, "EMPTY_SPEECH_TEXT", "error"),
		"Validator: detects EMPTY_SPEECH_TEXT",
	)
	_expect(
		_has_issue_code(issues, "EMPTY_CHOICE_TEXT", "error"),
		"Validator: detects EMPTY_CHOICE_TEXT",
	)
	_expect(_has_issue_code(issues, "UNKNOWN_ACTOR", "error"), "Validator: detects UNKNOWN_ACTOR")
	_expect(
		_has_issue_code(issues, "UNKNOWN_EMOTION", "error"),
		"Validator: detects UNKNOWN_EMOTION",
	)
	_expect(
		_has_issue_code(issues, "UNKNOWN_VARIABLE", "error"),
		"Validator: detects UNKNOWN_VARIABLE",
	)
	_expect(
		_has_issue_code(issues, "UNKNOWN_COMMAND", "error"),
		"Validator: detects UNKNOWN_COMMAND",
	)
	_expect(
		_has_issue_code(issues, "INVALID_PAYLOAD_JSON", "error"),
		"Validator: detects INVALID_PAYLOAD_JSON",
	)
	_expect(
		_has_issue_code(issues, "UNKNOWN_NEXT_EPISODE", "error"),
		"Validator: detects UNKNOWN_NEXT_EPISODE",
	)
	_expect(
		_has_issue_code(issues, "SPEECH_TOO_LONG", "warning"),
		"Validator: detects SPEECH_TOO_LONG warning",
	)
	_expect(
		_has_issue_code(issues, "CHOICE_TOO_LONG", "warning"),
		"Validator: detects CHOICE_TOO_LONG warning",
	)


func _test_csv_importer_demo_story() -> void:
	_expect(FileAccess.file_exists(DEMO_CSV_PATH), "Importer: demo_story.csv exists")
	var imported: StoryProject = CsvEpisodeImporter.import_from_file(
		DEMO_CSV_PATH,
		"Cape Lighthouse",
	)
	_expect(imported != null, "Importer: imported demo_story.csv")
	if imported == null:
		return

	_expect(imported.has_actor("narrator"), "Importer: actor narrator present")
	_expect(imported.has_actor("keeper"), "Importer: actor keeper present")
	_expect(imported.has_actor("guest"), "Importer: actor guest present")
	_expect(imported.has_actor("journal"), "Importer: actor journal present")

	_expect(imported.has_variable("greeting_tone"), "Importer: var greeting_tone present")
	_expect(imported.has_variable("beacon_lens"), "Importer: var beacon_lens present")
	_expect(imported.has_variable("lamp_cleaned"), "Importer: var lamp_cleaned present")
	_expect(imported.has_variable("log_action"), "Importer: var log_action present")

	_expect(imported.has_command("check_barometer"), "Importer: command check_barometer present")
	_expect(imported.has_command("select_lens"), "Importer: command select_lens present")
	_expect(imported.has_command("polish_lamp"), "Importer: command polish_lamp present")
	_expect(imported.has_command("open_logbook"), "Importer: command open_logbook present")

	var lens_cmd: CommandDef = imported.get_command("select_lens")
	_expect(
		lens_cmd != null and lens_cmd.mock_outputs.size() == 4,
		"Importer: select_lens has 4 mocks",
	)
	var polish_cmd: CommandDef = imported.get_command("polish_lamp")
	_expect(
		polish_cmd != null and polish_cmd.mock_outputs.size() == 2,
		"Importer: polish_lamp has 2 mocks",
	)

	var issues: Array[Dictionary] = EvaGraphValidator.validate_project(imported)
	var err_count: int = EvaGraphValidator.count_by_severity(
		issues,
		EvaGraphValidator.SEVERITY_ERROR,
	)
	var warn_count: int = EvaGraphValidator.count_by_severity(
		issues,
		EvaGraphValidator.SEVERITY_WARNING,
	)
	_expect(err_count == 0, "Importer: demo_story has 0 validator errors (got %d)" % err_count)
	_expect(warn_count == 0, "Importer: demo_story has 0 validator warnings (got %d)" % warn_count)

	# Verify non-overlapping layout coordinates
	var ep: EpisodeDef = imported.episodes[0]
	var seen_pos: Dictionary[String, bool] = { }
	var all_unique_pos: bool = true
	for nd: NodeDef in ep.nodes:
		var key: String = "%d,%d" % [roundi(nd.position.x), roundi(nd.position.y)]
		if seen_pos.has(key):
			all_unique_pos = false
		seen_pos[key] = true
	_expect(
		all_unique_pos,
		"Importer: all %d nodes have non-overlapping layout positions" % ep.nodes.size(),
	)

	# Verify saved demo_story.story.json matches fresh CSV import byte-for-byte
	var sample: StoryProject = StoryProject.load_from_file(DEMO_JSON_PATH)
	_expect(sample != null, "Sample: res://samples/demo_story.story.json loads cleanly")
	if sample != null:
		_expect(
			sample.to_json_string() == imported.to_json_string(),
			"Sample: saved demo_story.story.json matches fresh CSV import byte-for-byte",
		)


func _test_csv_importer_flat_table_inference() -> void:
	# Verifies compatibility with flat dialogue CSVs that have no explicit 'command' rows
	var flat_csv: String = """id,scene,speaker,emotion,condition,ru,en,notes
n1,intro,narrator,,,"Приветствие.","Greeting.","Start."
c1,pick,choice,,,"Вариант А","Option A","Choice: tone = warm."
c2,pick,choice,,,"Вариант Б","Option B","Choice: tone = cool."
r1,res,narrator,,tone == warm,"Тёплый ответ.","Warm reply.","Warm."
r2,res,narrator,,tone == cool,"Спокойный ответ.","Cool reply.","Cool."
b1,item,narrator,,item_id == item_1,"Предмет 1.","Item 1.","Item 1."
b2,item,narrator,,item_id == item_2,"Предмет 2.","Item 2.","Item 2."
p1,prog,narrator,,progress >= 50,"Половина пути.","Halfway.","Mid."
p2,prog,narrator,,progress >= 90,"Готово.","Done.","Done."
"""
	var proj: StoryProject = CsvEpisodeImporter.import_from_csv_text(flat_csv, "Flat Test")
	_expect(proj != null, "Flat CSV: parsed successfully")
	if proj == null:
		return
	_expect(proj.has_command("select_item_id"), "Flat CSV: inferred select_item_id command")
	_expect(proj.has_command("update_progress"), "Flat CSV: inferred update_progress command")
	var issues: Array[Dictionary] = EvaGraphValidator.validate_project(proj)
	var errs: int = EvaGraphValidator.count_by_severity(issues, EvaGraphValidator.SEVERITY_ERROR)
	_expect(errs == 0, "Flat CSV: inferred graph validates with 0 errors (got %d)" % errs)


func _test_deterministic_export() -> void:
	var sample: StoryProject = StoryProject.load_from_file(DEMO_JSON_PATH)
	_expect(sample != null, "Export determinism: sample loaded")
	if sample == null:
		return

	var dir_a: String = "user://eva_unit_det_a/scenario"
	var dir_b: String = "user://eva_unit_det_b/scenario"
	var res_a: Dictionary = ScenarioExporter.export_to_dir(sample, dir_a)
	var res_b: Dictionary = ScenarioExporter.export_to_dir(sample, dir_b)
	_expect(EvaJsonUtil.get_bool(res_a, "ok", false), "Export determinism: export A succeeded")
	_expect(EvaJsonUtil.get_bool(res_b, "ok", false), "Export determinism: export B succeeded")

	var files_a: Array[String] = EvaJsonUtil.get_str_array(res_a, "files")
	var files_b: Array[String] = EvaJsonUtil.get_str_array(res_b, "files")
	_expect(
		files_a.size() == files_b.size() and files_a.size() >= 8,
		"Export determinism: same file count (%d)" % files_a.size(),
	)

	var all_identical: bool = true
	for i: int in range(mini(files_a.size(), files_b.size())):
		var bytes_a: PackedByteArray = FileAccess.get_file_as_bytes(
			ProjectSettings.globalize_path(files_a[i])
		)
		var bytes_b: PackedByteArray = FileAccess.get_file_as_bytes(
			ProjectSettings.globalize_path(files_b[i])
		)
		if bytes_a != bytes_b:
			all_identical = false
			break
	_expect(all_identical, "Export determinism: 2 exports are byte-for-byte identical")

	_remove_dir_recursive(ProjectSettings.globalize_path("user://eva_unit_det_a"))
	_remove_dir_recursive(ProjectSettings.globalize_path("user://eva_unit_det_b"))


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
