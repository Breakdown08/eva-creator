extends SceneTree

const DEMO_CSV_PATH: String = "res://samples/demo_story.csv"
const DEMO_JSON_PATH: String = "res://samples/demo_story.story.json"

var _passed: int = 0
var _failures: Array[String] = []


func _initialize() -> void:
	_test_project_serialization()
	_test_validator_all_rules()
	_test_validator_loops_and_duplicates()
	_test_episode_and_port_mutations()
	_test_condition_parser_quotes()
	_test_csv_importer_demo_story()
	_test_csv_importer_flat_table_inference()
	_test_csv_bom_handling()
	_test_deterministic_export()
	_test_export_stale_cleanup_and_empty_choice_id()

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


func _test_validator_loops_and_duplicates() -> void:
	var p: StoryProject = StoryProject.create_starter("LoopDupTest")
	p.actors.append(ActorDef.create("hero", "Duplicate Hero", [], "#ffffff"))
	p.variables.append(VarDef.create("flag", VarDef.TYPE_BOOL, "false"))
	p.variables.append(VarDef.create("flag", VarDef.TYPE_BOOL, "true"))
	p.commands.append(CommandDef.create("cmd_a", "A", []))
	p.commands.append(CommandDef.create("cmd_a", "A dup", []))
	p.episodes.append(EpisodeDef.create("episode_01", "Dup Ep"))

	var ep: EpisodeDef = p.episodes[0]
	var bad_id_node: NodeDef = NodeDef.create("bad:node", NodeDef.TYPE_SPEECH)
	bad_id_node.actor_id = "hero"
	bad_id_node.text_ru = "Hi"
	bad_id_node.text_en = "E".repeat(205)
	ep.nodes.append(bad_id_node)

	var sv: NodeDef = NodeDef.create("sv_loop", NodeDef.TYPE_SET_VAR)
	sv.var_id = "flag"
	sv.op = "+="
	sv.value = "true"
	ep.nodes.append(sv)

	var br: NodeDef = NodeDef.create("br_loop", NodeDef.TYPE_BRANCH)
	br.branches.append({ "label": "t", "condition": "flag == true" })
	ep.nodes.append(br)

	var ch: NodeDef = NodeDef.create("ch_cond", NodeDef.TYPE_CHOICE)
	ch.choices.append({ "id": "dup", "text_ru": "A", "text_en": "", "condition": "flag == true" })
	ch.choices.append({ "id": "dup", "text_ru": "B", "text_en": "", "condition": "flag == false" })
	ep.nodes.append(ch)

	var _c1: bool = ep.add_connection("intro_01", 0, "sv_loop", 0)
	var _c2: bool = ep.add_connection("sv_loop", 0, "br_loop", 0)
	var _c3: bool = ep.add_connection("br_loop", 0, "sv_loop", 0)
	var _c4: bool = ep.add_connection("br_loop", 1, "ch_cond", 0)
	var _c5: bool = ep.add_connection("ch_cond", 0, "end_01", 0)
	var _c6: bool = ep.add_connection("ch_cond", 1, "end_01", 0)
	# Illegal connection targeting START + out-of-range port
	ep.connections.append(ConnectionDef.create("bad:node", 0, "start", 0))
	ep.connections.append(ConnectionDef.create("intro_01", 9, "end_01", 0))

	var issues: Array[Dictionary] = EvaGraphValidator.validate_project(p)
	_expect(_has_issue_code(issues, "INSTANT_LOOP", "error"), "M-05: detects INSTANT_LOOP")
	_expect(
		_has_issue_code(issues, "DUPLICATE_EPISODE_ID", "error"),
		"M-05: detects DUPLICATE_EPISODE_ID",
	)
	_expect(
		_has_issue_code(issues, "DUPLICATE_ACTOR_ID", "error"),
		"M-05: detects DUPLICATE_ACTOR_ID",
	)
	_expect(
		_has_issue_code(issues, "DUPLICATE_VARIABLE_ID", "error"),
		"M-05: detects DUPLICATE_VARIABLE_ID",
	)
	_expect(
		_has_issue_code(issues, "DUPLICATE_COMMAND_ID", "error"),
		"M-05: detects DUPLICATE_COMMAND_ID",
	)
	_expect(
		_has_issue_code(issues, "DUPLICATE_CHOICE_ID", "error"),
		"M-05: detects DUPLICATE_CHOICE_ID",
	)
	_expect(_has_issue_code(issues, "INVALID_NODE_ID", "error"), "M-04: detects INVALID_NODE_ID")
	_expect(
		_has_issue_code(issues, "CONNECTION_TO_START", "error"),
		"M-05: detects CONNECTION_TO_START",
	)
	_expect(
		_has_issue_code(issues, "INVALID_CONNECTION_PORT", "error"),
		"M-05: detects INVALID_CONNECTION_PORT",
	)
	_expect(
		_has_issue_code(issues, "NO_UNCONDITIONAL_CHOICE", "warning"),
		"M-03: detects NO_UNCONDITIONAL_CHOICE warning",
	)
	_expect(
		_has_issue_code(issues, "INCOMPATIBLE_OP", "warning"),
		"m-07: detects INCOMPATIBLE_OP warning on bool +=",
	)
	_expect(
		_has_issue_code(issues, "SPEECH_TOO_LONG", "warning"),
		"m-07: detects SPEECH_TOO_LONG on text_en",
	)


func _test_episode_and_port_mutations() -> void:
	# C-02: rename_episode updates END.next_episode_id references
	var p: StoryProject = StoryProject.create_starter("MutTest")
	var ep2: EpisodeDef = EpisodeDef.create("episode_02", "Ep 2")
	ep2.nodes.append(NodeDef.create("start", NodeDef.TYPE_START))
	ep2.nodes.append(NodeDef.create("end_02", NodeDef.TYPE_END))
	var _ce2: bool = ep2.add_connection("start", 0, "end_02", 0)
	p.episodes.append(ep2)
	var end1: NodeDef = p.episodes[0].get_node_by_id("end_01")
	end1.next_episode_id = "episode_02"
	_expect(p.rename_episode("episode_02", "ep_finale"), "C-02: rename_episode succeeded")
	_expect(end1.next_episode_id == "ep_finale", "C-02: END.next_episode_id updated to ep_finale")

	# M-09: unique episode ID generation after deleting middle episode
	var ep3: EpisodeDef = EpisodeDef.create("episode_03", "Ep 3")
	p.episodes.append(ep3)
	var next_gen: String = p.generate_episode_id("episode")
	_expect(
		next_gen == "episode_02" and not p.has_episode(next_gen),
		"M-09: generate_episode_id yields unused episode_02",
	)

	# M-04: ID validation rejects special characters
	_expect(EpisodeDef.is_valid_id("act_01-b"), "M-04: accepts valid ID act_01-b")
	_expect(not EpisodeDef.is_valid_id("act:01"), "M-04: rejects colon in node ID")
	_expect(not EpisodeDef.is_valid_id("scene.01"), "M-04: rejects dot in node ID")
	_expect(
		not p.episodes[0].rename_node("intro_01", "intro:01"),
		"M-04: rename_node blocks invalid ID",
	)

	# M-01: deleting CHOICE/BRANCH port shifts surviving ports and preserves else
	var ep: EpisodeDef = p.episodes[0]
	var br: NodeDef = NodeDef.create("br_test", NodeDef.TYPE_BRANCH)
	br.branches.append({ "label": "b0", "condition": "x == 1" })
	br.branches.append({ "label": "b1", "condition": "x == 2" })
	var n_a: NodeDef = NodeDef.create("n_a", NodeDef.TYPE_END)
	var n_b: NodeDef = NodeDef.create("n_b", NodeDef.TYPE_END)
	var n_c: NodeDef = NodeDef.create("n_c", NodeDef.TYPE_END)
	ep.nodes.append(br)
	ep.nodes.append(n_a)
	ep.nodes.append(n_b)
	ep.nodes.append(n_c)
	var _cb0: bool = ep.add_connection("br_test", 0, "n_a", 0)
	var _cb1: bool = ep.add_connection("br_test", 1, "n_b", 0)
	var _cb2: bool = ep.add_connection("br_test", 2, "n_c", 0)
	br.branches.remove_at(0)
	ep.remove_output_port_and_shift("br_test", 0)
	_expect(
		ep.get_first_outgoing_target("br_test", 0) == "n_b",
		"M-01: surviving branch shifted to port 0 -> n_b",
	)
	_expect(
		ep.get_first_outgoing_target("br_test", 1) == "n_c",
		"M-01: else port shifted to port 1 -> n_c",
	)


func _test_condition_parser_quotes() -> void:
	var parsed: Dictionary = EvaConditionEval.parse_condition("tag != \"a == b\"")
	_expect(
		EvaJsonUtil.get_bool(parsed, "valid", false),
		"m-05: quote-aware parser handles operator inside quotes",
	)
	_expect(
		EvaJsonUtil.get_str(parsed, "op", "") == "!=",
		"m-05: splits on leftmost != outside quotes",
	)
	_expect(EvaJsonUtil.get_str(parsed, "rhs", "") == "a == b", "m-05: preserves RHS 'a == b'")
	_expect(
		EvaConditionEval.evaluate("tag != \"a == b\"", { "tag": "hello" }, { "tag": "string" }),
		"m-05: evaluates tag != \"a == b\" as true when tag=='hello'",
	)
	_expect(
		not EvaConditionEval.evaluate("tag != \"a == b\"", { "tag": "a == b" }, { "tag": "string" }),
		"m-05: evaluates tag != \"a == b\" as false when tag=='a == b'",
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
	# Verifies compatibility with flat dialogue CSVs, bool inference, and out-of-order reactions (m-06)
	var flat_csv: String = """id,scene,speaker,emotion,condition,ru,en,notes
n1,intro,narrator,,,"Приветствие.","Greeting.","Start."
c1,pick,choice,,,"Вариант А","Option A","Choice: is_warm = true."
c2,pick,choice,,,"Вариант Б","Option B","Choice: is_warm = false."
r2,res,narrator,,is_warm == false,"Спокойный ответ.","Cool reply.","Cool."
r1,res,narrator,,is_warm == true,"Тёплый ответ.","Warm reply.","Warm."
b1,item,narrator,,item_id == item_1,"Предмет 1.","Item 1.","Item 1."
b2,item,narrator,,item_id == item_2,"Предмет 2.","Item 2.","Item 2."
p1,prog,narrator,,progress >= 50,"Половина пути.","Halfway.","Mid."
p2,prog,narrator,,progress >= 90,"Готово.","Done.","Done."
"""
	var proj: StoryProject = CsvEpisodeImporter.import_from_csv_text(flat_csv, "Flat Test")
	_expect(proj != null, "Flat CSV: parsed successfully")
	if proj == null:
		return
	var is_warm_var: VarDef = proj.get_variable("is_warm")
	_expect(
		is_warm_var != null and is_warm_var.var_type == VarDef.TYPE_BOOL,
		"m-06: choice bool assignment inferred as bool",
	)
	var set_true_target: String = proj.episodes[0].get_first_outgoing_target("set_is_warm_true", 0)
	_expect(
		set_true_target == "r1",
		"m-06: out-of-order choice reaction matched by condition value (true -> r1)",
	)
	_expect(proj.has_command("select_item_id"), "Flat CSV: inferred select_item_id command")
	_expect(proj.has_command("update_progress"), "Flat CSV: inferred update_progress command")
	var issues: Array[Dictionary] = EvaGraphValidator.validate_project(proj)
	var errs: int = EvaGraphValidator.count_by_severity(issues, EvaGraphValidator.SEVERITY_ERROR)
	_expect(errs == 0, "Flat CSV: inferred graph validates with 0 errors (got %d)" % errs)


func _test_csv_bom_handling() -> void:
	var body: String = (
		'"id","scene","speaker","emotion","condition","ru","en","notes"\n'
		+ '"a1","s","narrator","","","Привет","Hi",""\n'
	)
	var plain_rows: Array[PackedStringArray] = EvaCsvUtil.parse_csv(body)
	_expect(
		plain_rows.size() == 2 and plain_rows[0][0] == "id",
		"CSV: quoted header without BOM keeps first character",
	)
	var bom_rows: Array[PackedStringArray] = EvaCsvUtil.parse_csv(char(0xFEFF) + body)
	_expect(bom_rows.size() == 2 and bom_rows[0][0] == "id", "CSV: leading BOM is stripped")
	var unquoted_rows: Array[PackedStringArray] = EvaCsvUtil.parse_csv("id,ru\nx,y\n")
	_expect(unquoted_rows[0][0] == "id", "CSV: unquoted header without BOM keeps first character")
	_expect(CsvEpisodeImporter.import_from_csv_text(body) != null, "CSV: quoted file imports")
	_expect(
		CsvEpisodeImporter.import_from_csv_text(char(0xFEFF) + body) != null,
		"CSV: BOM file imports",
	)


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


func _test_export_stale_cleanup_and_empty_choice_id() -> void:
	var p: StoryProject = StoryProject.create_starter("StaleTest")
	var ch: NodeDef = NodeDef.create("ch_empty", NodeDef.TYPE_CHOICE)
	ch.choices.append({ "id": "", "text_ru": "Первый", "text_en": "First", "condition": "" })
	ch.choices.append({ "id": "", "text_ru": "Второй", "text_en": "Second", "condition": "" })
	p.episodes[0].nodes.append(ch)
	var _c1: bool = p.episodes[0].add_connection("intro_01", 0, "ch_empty", 0)
	var _c2: bool = p.episodes[0].add_connection("ch_empty", 0, "end_01", 0)
	var _c3: bool = p.episodes[0].add_connection("ch_empty", 1, "end_01", 0)

	var ep2: EpisodeDef = EpisodeDef.create("episode_02", "Ep 2")
	ep2.nodes.append(NodeDef.create("start", NodeDef.TYPE_START))
	ep2.nodes.append(NodeDef.create("end_02", NodeDef.TYPE_END))
	var _ce2: bool = ep2.add_connection("start", 0, "end_02", 0)
	p.episodes.append(ep2)

	var out_dir: String = "user://eva_unit_stale/scenario"
	var _r1: Dictionary = ScenarioExporter.export_to_dir(p, out_dir)
	_expect(
		FileAccess.file_exists(out_dir + "/episodes/ep_episode_02.gd"),
		"M-10: ep_episode_02.gd exported initially",
	)
	var csv_text: String = FileAccess.get_file_as_string(out_dir + "/l10n/strings.csv")
	_expect(
		csv_text.contains("episode_01.ch_empty.opt_0"),
		"M-06: empty choice.id 0 falls back to opt_0",
	)
	_expect(
		csv_text.contains("episode_01.ch_empty.opt_1"),
		"M-06: empty choice.id 1 falls back to opt_1",
	)

	# Remove episode_02 and re-export -> stale ep_episode_02.gd must be removed
	p.episodes.remove_at(1)
	var _r2: Dictionary = ScenarioExporter.export_to_dir(p, out_dir)
	_expect(
		not FileAccess.file_exists(out_dir + "/episodes/ep_episode_02.gd"),
		"M-10: stale ep_episode_02.gd deleted on re-export",
	)
	_remove_dir_recursive(ProjectSettings.globalize_path("user://eva_unit_stale"))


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
