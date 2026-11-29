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
		await _test_corrupted_state(packed)
	_expect(_finished, "scene suite ran to completion")
	_expect(LauncherFs.remove_tree(_tmp, "user://"), "temp dir removed")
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
	var shortcut_home: String = ProjectSettings.globalize_path(_tmp.path_join("дом с пробелом"))
	main.shortcut_data_dir = shortcut_home.path_join(".local/share")
	main.shortcut_exec_path = shortcut_home.path_join("Eva Creator/eva-creator-launcher.x86_64")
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
	_expect(
		DirAccess.dir_exists_absolute(stale),
		"unknown version dir kept without a trusted state",
	)
	_expect(
		main.installed_label.text == "Установлено: ничего",
		"installed label: %s" % main.installed_label.text,
	)
	_expect(main.launch_button.disabled, "launch disabled without install")
	_expect(main.install_button.disabled, "install disabled before check")
	_expect(not main.rollback_button.visible, "rollback hidden without previous")
	_expect(not main.progress_bar.visible, "progress hidden when idle")
	_expect(
		main.shortcut_check.visible and main.shortcut_check.button_pressed,
		"shortcut option shown and enabled by default",
	)
	_expect(main.sync_shortcut().is_empty(), "shortcut: nothing to do without install")
	_expect(
		not LauncherShortcut.is_installed(main.shortcut_data_dir),
		"shortcut: not created before an install",
	)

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
	_expect(main.rollback_button.text == "Вернуться на v0.2.0", "return to newer is labelled")

	var _r3: PackedStringArray = main.state.record_install(_entry("v0.3.0-dev.12"))
	main.apply_releases(releases, false)
	_expect(
		main.install_button.text == "Установлена новейшая версия",
		"no downgrade offered: %s" % main.install_button.text,
	)
	_expect(main.install_button.disabled, "install disabled when newer is installed")
	_expect(main.status_label.text == "У вас последняя версия.", "status for newer installed")
	main.channel_check.button_pressed = true
	await process_frame
	await process_frame
	var buttons: Control = main.find_child("Buttons", true, false) as Control
	var right_edge: float = 0.0
	for child: Node in buttons.get_children():
		var button: Control = child as Control
		if button.visible:
			right_edge = maxf(right_edge, button.get_global_rect().end.x)
	_expect(
		right_edge <= main.size.x,
		"buttons wrap with long tags (%.0f <= %.0f)" % [right_edge, main.size.x],
	)
	var window_height: int = ProjectSettings.get_setting("display/window/size/viewport_height", 0)
	_expect(
		window_height > 0 and window_height <= 680,
		"window height fits 1280x720 with a panel (%d)" % window_height,
	)
	_expect(
		main.find_child("Scroll", true, false) is ScrollContainer,
		"content scrolls when the window is small",
	)
	main.channel_check.button_pressed = false
	await process_frame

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
	await _test_shortcut_option(main)

	var focus_violations: Array[String] = []
	_check_focus(main, focus_violations)
	_expect(focus_violations.is_empty(), "no focusable buttons: %s" % ", ".join(focus_violations))
	var missing: Array[String] = []
	_check_glyphs(main, ThemeDB.fallback_font, missing)
	_expect(missing.is_empty(), "all glyphs in fallback font: %s" % ", ".join(missing))

	main.queue_free()
	await process_frame
	_finished = true


## The menu entry follows the option: created after an install (sync_shortcut() is what
## install_latest() calls), removed when unchecked, recreated when checked again.
func _test_shortcut_option(main: LauncherMain) -> void:
	var data_dir: String = main.shortcut_data_dir
	var desktop: String = LauncherShortcut.desktop_path(data_dir)
	_expect(main.sync_shortcut().is_empty(), "shortcut: created after install")
	_expect(
		FileAccess.get_file_as_string(desktop)
		== LauncherShortcut.desktop_entry(main.shortcut_exec_path),
		"shortcut: entry points to the launcher",
	)
	_expect(
		FileAccess.file_exists(LauncherShortcut.icon_path(data_dir, 256)),
		"shortcut: icon installed",
	)
	main.shortcut_check.button_pressed = false
	await process_frame
	_expect(not FileAccess.file_exists(desktop), "shortcut: removed when unchecked")
	_expect(
		not FileAccess.file_exists(LauncherShortcut.icon_path(data_dir, 256)),
		"shortcut: icons removed when unchecked",
	)
	_expect(main.status_label.text.contains("удалён"), "shortcut: removal reported")
	var state_path: String = _tmp.path_join(LauncherConfig.STATE_FILE)
	_expect(not LauncherState.load_from(state_path).desktop_shortcut, "shortcut: option saved")
	_expect(main.sync_shortcut().is_empty(), "shortcut: install keeps it off")
	_expect(not FileAccess.file_exists(desktop), "shortcut: disabled option is respected")
	main.shortcut_check.button_pressed = true
	await process_frame
	_expect(FileAccess.file_exists(desktop), "shortcut: recreated when checked")
	_expect(LauncherState.load_from(state_path).desktop_shortcut, "shortcut: option re-enabled")


## [M-11] Starting with a corrupted state.json keeps and re-detects installed versions.
func _test_corrupted_state(packed: PackedScene) -> void:
	var base: String = _tmp.path_join("corrupted")
	var runner: String = LauncherLogic.runner_binary_name(OS.get_executable_path())
	for tag: String in ["v0.1.1", "v0.2.0"]:
		var dir: String = base.path_join("versions").path_join(tag)
		var _a: bool = LauncherFs.write_bytes(dir.path_join(runner), PackedByteArray([1]))
		var _b: bool = LauncherFs.write_bytes(
			LauncherLogic.runner_pck_path(dir.path_join(runner)),
			PackedByteArray([1]),
		)
	var state_path: String = base.path_join(LauncherConfig.STATE_FILE)
	var stale: LauncherState = LauncherState.new()
	var _r: PackedStringArray = stale.record_install(_entry("v0.1.1"))
	_expect(
		LauncherFs.write_bytes(
			LauncherState.backup_path(state_path),
			JSON.stringify(stale.to_dict()).to_utf8_buffer(),
		),
		"[M-14] stale backup (v0.1.1 only) written",
	)
	_expect(
		LauncherFs.write_bytes(state_path, "{\"current\": {\"tag\": \"v0.1".to_utf8_buffer()),
		"corrupt state written",
	)
	var main: LauncherMain = packed.instantiate() as LauncherMain
	main.auto_check_on_ready = false
	main.base_dir = base
	root.add_child(main)
	await process_frame
	_expect(
		not main.shortcut_check.visible,
		"shortcut option hidden when the launcher is not an exported binary",
	)
	_expect(
		DirAccess.dir_exists_absolute(base.path_join("versions/v0.1.1")),
		"corrupt state: v0.1.1 kept",
	)
	_expect(
		DirAccess.dir_exists_absolute(base.path_join("versions/v0.2.0")),
		"corrupt state: v0.2.0 kept",
	)
	_expect(
		main.state.current != null and main.state.current.tag == "v0.2.0",
		"corrupt state: current recovered",
	)
	_expect(main.rollback_button.text == "Откатить на v0.1.1", "corrupt state: previous recovered")
	_expect(
		main.status_label.text.contains("восстановлены"),
		"corrupt state: user told (%s)" % main.status_label.text,
	)
	_expect(FileAccess.file_exists(state_path + ".corrupted"), "corrupt state: broken copy kept")
	var saved: LauncherState = LauncherState.load_from(state_path)
	_expect(
		saved.current != null and saved.current.tag == "v0.2.0",
		"corrupt state: repaired state saved",
	)
	main.queue_free()
	await process_frame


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
		_scan((node as RichTextLabel).get_parsed_text(), font, missing)
	for child: Node in node.get_children():
		_check_glyphs(child, font, missing)


func _scan(text: String, font: Font, missing: Array[String]) -> void:
	for i: int in range(text.length()):
		var code: int = text.unicode_at(i)
		if code > 32 and not font.has_char(code):
			var desc: String = "U+%04X" % code
			if not missing.has(desc):
				missing.append(desc)
