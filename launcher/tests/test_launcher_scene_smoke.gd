extends SceneTree
## Headless smoke test of the launcher scene (no network: auto check disabled, fixtures injected).

const SCENE_PATH: String = "res://scenes/launcher_main.tscn"

var _passed: int = 0
var _failures: Array[String] = []
var _fixtures: String = "res://tests/fixtures"
var _tmp: String = ""
var _finished: bool = false


func _initialize() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--fixtures="):
			_fixtures = arg.trim_prefix("--fixtures=")
	_tmp = "user://launcher_smoke_test_%d" % Time.get_ticks_usec()
	_run()


func _run() -> void:
	await process_frame
	_expect(LauncherFs.ensure_dir(_tmp), "temp dir created")
	var packed: PackedScene = load(SCENE_PATH)
	_expect(packed != null, "scene loads")
	if packed != null:
		await _test_scene(packed)
	_expect(_finished, "scene suite ran to completion")
	_expect(LauncherFs.remove_recursive(_tmp), "temp dir removed")
	if _failures.is_empty():
		print("LAUNCHER SCENE SMOKE PASSED: %d checks OK, 0 failures." % _passed)
		quit(0)
	else:
		printerr("LAUNCHER SCENE SMOKE FAILED: %d passed, %d failed:" % [_passed, _failures.size()])
		for msg: String in _failures:
			printerr("  - %s" % msg)
		quit(1)


func _expect(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
	else:
		_failures.append(label)


func _test_scene(packed: PackedScene) -> void:
	var main: LauncherMain = packed.instantiate() as LauncherMain
	_expect(main != null, "root is LauncherMain")
	if main == null:
		return
	main.auto_check_on_ready = false
	main.base_dir = _tmp
	var leftover: String = _tmp.path_join("versions/.staging-v9.9.9")
	var stale: String = _tmp.path_join("versions/v0.0.1")
	_expect(
		LauncherFs.ensure_dir(leftover) and LauncherFs.ensure_dir(stale),
		"leftover dirs prepared",
	)
	root.add_child(main)
	await process_frame
	await process_frame

	_expect(main.state != null and main.state.current == null, "fresh state: nothing installed")
	_expect(
		not DirAccess.dir_exists_absolute(leftover),
		"interrupted install leftovers removed on start",
	)
	_expect(not DirAccess.dir_exists_absolute(stale), "unreferenced version removed on start")
	_expect(
		main.installed_label.text == "Установлено: ничего",
		"installed label: %s" % main.installed_label.text,
	)
	_expect(main.launch_button.disabled, "launch disabled without install")
	_expect(main.install_button.disabled, "install disabled before check")
	_expect(not main.rollback_button.visible, "rollback hidden without previous")
	_expect(not main.progress_bar.visible, "progress hidden when idle")

	var releases_json: String = FileAccess.get_file_as_string(_fixtures.path_join("releases.json"))
	var releases: Array[ReleaseInfo] = LauncherLogic.parse_releases(releases_json).releases
	main.apply_releases(releases, false)
	_expect(main.latest != null and main.latest.tag == "v0.2.0", "stable latest shown")
	_expect(
		main.install_button.text == "Установить v0.2.0",
		"install text: %s" % main.install_button.text,
	)
	_expect(not main.install_button.disabled, "install enabled after check")
	_expect(main.notes_view.text == "Лаунчер и быстрые обновления", "release notes shown")

	main.channel_check.button_pressed = true
	await process_frame
	_expect(main.state.channel == LauncherConfig.CHANNEL_DEV, "channel switched to dev")
	_expect(main.latest != null and main.latest.tag == "v0.3.0-dev.2", "dev latest shown")
	_expect(main.latest_label.text.contains("тестовая"), "dev release marked")
	var saved: LauncherState = LauncherState.load_from(_tmp.path_join(LauncherConfig.STATE_FILE))
	_expect(saved.channel == LauncherConfig.CHANNEL_DEV, "channel persisted")
	main.channel_check.button_pressed = false
	await process_frame

	main.apply_latest_meta(
		ReleaseMeta.parse(
			FileAccess.get_file_as_string(_fixtures.path_join("release_meta_new_engine.json"))
		)
	)
	_expect(main.launcher_notice.visible, "newer launcher notice visible")
	_expect(main.launcher_notice_label.text.contains("1.2.0"), "notice names new launcher version")
	main.apply_latest_meta(
		ReleaseMeta.parse(
			FileAccess.get_file_as_string(_fixtures.path_join("release_meta_v0.2.0.json"))
		)
	)
	_expect(not main.launcher_notice.visible, "notice hidden for same launcher version")

	var _r1: PackedStringArray = main.state.record_install(_entry("v0.1.1"))
	var _r2: PackedStringArray = main.state.record_install(_entry("v0.2.0"))
	main.apply_releases(releases, false)
	_expect(main.install_button.text == "Переустановить", "reinstall text for current version")
	_expect(
		main.rollback_button.visible and main.rollback_button.text == "Откатить на v0.1.1",
		"rollback button",
	)
	_expect(not main.launch_button.disabled, "launch enabled with install")
	main.rollback()
	_expect(main.state.current.tag == "v0.1.1", "rollback applied")
	_expect(main.install_button.text == "Обновить до v0.2.0", "update text after rollback")
	_expect(main.rollback_button.text == "Откатить на v0.2.0", "rollback back to newer")

	main.launch()
	_expect(
		main.status_label.text.contains("не найдены"),
		"launch reports missing files: %s" % main.status_label.text,
	)
	_expect(main.get_tree() != null, "launcher still running after failed launch")

	main.show_check_error(LauncherLogic.OFFLINE_MESSAGE)
	_expect(main.status_label.text == LauncherLogic.OFFLINE_MESSAGE, "offline message shown")
	_expect(not main.launch_button.disabled, "offline: installed version still launchable")
	_expect(main.install_button.disabled, "offline: install disabled")

	main.close_check.button_pressed = false
	_expect(not LauncherState.load_from(_tmp.path_join(LauncherConfig.STATE_FILE)).close_on_launch, "close setting saved")

	var focus_violations: Array[String] = []
	_check_focus(main, focus_violations)
	_expect(focus_violations.is_empty(), "no focusable buttons: %s" % ", ".join(focus_violations))
	var missing: Array[String] = []
	_check_glyphs(main, ThemeDB.fallback_font, missing)
	_expect(missing.is_empty(), "all glyphs in fallback font: %s" % ", ".join(missing))

	main.queue_free()
	await process_frame
	_finished = true


func _entry(tag: String) -> InstalledVersion:
	return InstalledVersion.create(
		tag,
		tag.trim_prefix("v"),
		LauncherConfig.KIND_PCK,
		"eva-creator-%s.pck" % tag,
		"4.7.2",
	)


func _check_focus(node: Node, violations: Array[String]) -> void:
	if node is BaseButton and (node as BaseButton).focus_mode != Control.FOCUS_NONE:
		violations.append(String(node.name))
	for child: Node in node.get_children():
		_check_focus(child, violations)


func _check_glyphs(node: Node, font: Font, missing: Array[String]) -> void:
	if node is Label:
		_scan((node as Label).text, font, missing)
	elif node is Button:
		_scan((node as Button).text, font, missing)
	elif node is RichTextLabel:
		_scan((node as RichTextLabel).text, font, missing)
	for child: Node in node.get_children():
		_check_glyphs(child, font, missing)


func _scan(text: String, font: Font, missing: Array[String]) -> void:
	for i: int in range(text.length()):
		var code: int = text.unicode_at(i)
		if code > 32 and not font.has_char(code):
			var desc: String = "U+%04X" % code
			if not missing.has(desc):
				missing.append(desc)
