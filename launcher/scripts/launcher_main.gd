class_name LauncherMain
extends Control
## Launcher window: shows installed/latest versions, installs updates, rolls back, launches the editor.

const COLOR_BG: Color = Color("#181c24")
const COLOR_CARD: Color = Color("#212632")
const COLOR_ACCENT: Color = Color("#3d6fa8")
const COLOR_TEXT: Color = Color("#e6eaf2")
const COLOR_MUTED: Color = Color("#98a3b8")
const COLOR_ERROR: Color = Color("#e85d5d")
const COLOR_OK: Color = Color("#4fbf7f")
const FONT_SIZE: int = 20
const NO_NOTES_TEXT: String = "Описание изменений отсутствует."

## Disabled by tests so that the scene never touches the network.
@export var auto_check_on_ready: bool = true
## Root for state.json and versions/ (tests point it to a temporary directory).
@export var base_dir: String = "user://"

var state: LauncherState = null
var latest: ReleaseInfo = null
var latest_meta: ReleaseMeta = null

var installed_label: Label = null
var latest_label: Label = null
var channel_check: CheckButton = null
var notes_view: RichTextLabel = null
var launcher_notice: HBoxContainer = null
var launcher_notice_label: Label = null
var status_label: Label = null
var progress_bar: ProgressBar = null
var launch_button: Button = null
var install_button: Button = null
var rollback_button: Button = null
var refresh_button: Button = null
var close_check: CheckBox = null

var _installer: LauncherInstaller = null
var _releases: Array[ReleaseInfo] = []
var _busy: bool = false
var _checked: bool = false


func _ready() -> void:
	theme = _build_theme()
	_installer = LauncherInstaller.new()
	_installer.name = "Installer"
	_installer.base_dir = base_dir
	add_child(_installer)
	var _conn: int = _installer.progress_changed.connect(_on_progress_changed)
	_build_ui()
	state = LauncherState.load_from(_installer.state_path())
	_installer.prune_versions(state, true)
	channel_check.set_pressed_no_signal(state.channel == LauncherConfig.CHANNEL_DEV)
	close_check.set_pressed_no_signal(state.close_on_launch)
	_refresh_view()
	if auto_check_on_ready:
		check_updates()
	else:
		_set_status("Нажмите «Проверить обновления».", COLOR_MUTED)


func _exit_tree() -> void:
	if _installer != null:
		_installer.cancel()

# --- Actions --------------------------------------------------------------------------------


func check_updates() -> void:
	if _busy:
		return
	_set_busy(true)
	_set_status("Проверка обновлений…", COLOR_MUTED)
	var response: HttpResponse = await _installer.http().get_url(
		LauncherConfig.RELEASES_API_URL,
		LauncherConfig.ACCEPT_API,
	)
	var list: ReleaseList = LauncherLogic.releases_from_response(
		response,
		Time.get_unix_time_from_system(),
	)
	_set_busy(false)
	if not list.error.is_empty():
		show_check_error(list.error)
		return
	apply_releases(list.releases, true)


## Shows a failed update check; the installed version stays launchable.
func show_check_error(message: String) -> void:
	_checked = false
	_releases.clear()
	latest = null
	latest_meta = null
	_refresh_view()
	_set_status(message, COLOR_ERROR)


func apply_releases(releases: Array[ReleaseInfo], fetch_meta: bool) -> void:
	_releases = releases
	_checked = true
	_select_latest(fetch_meta)


func apply_latest_meta(meta: ReleaseMeta) -> void:
	latest_meta = meta
	_refresh_view()


func _select_latest(fetch_meta: bool) -> void:
	latest = LauncherLogic.select_latest(_releases, state.channel)
	latest_meta = null
	_refresh_view()
	if latest == null:
		_set_status("В выбранном канале пока нет доступных версий.", COLOR_MUTED)
		return
	if state.current != null and state.current.tag == latest.tag:
		_set_status("У вас последняя версия.", COLOR_OK)
	else:
		_set_status("Доступна версия %s." % latest.tag, COLOR_TEXT)
	if fetch_meta:
		var wanted: ReleaseInfo = latest
		_set_busy(true)
		var meta: ReleaseMeta = await _installer.fetch_meta(wanted)
		_set_busy(false)
		if wanted == latest:
			apply_latest_meta(meta)


func install_latest() -> void:
	if _busy or latest == null:
		return
	_set_busy(true)
	progress_bar.value = 0.0
	progress_bar.visible = true
	var outcome: InstallOutcome = await _installer.install(latest, state)
	progress_bar.visible = false
	_set_busy(false)
	if not outcome.ok:
		_set_status(outcome.error, COLOR_ERROR)
		_refresh_view()
		return
	latest_meta = outcome.meta
	_refresh_view()
	_set_status("Версия %s установлена. Можно запускать." % outcome.entry.display_name(), COLOR_OK)


func rollback() -> void:
	if _busy or not state.rollback():
		return
	if state.save_to(_installer.state_path()) != OK:
		_set_status("Не удалось сохранить настройки лаунчера.", COLOR_ERROR)
	else:
		_set_status("Текущая версия: %s." % state.current.display_name(), COLOR_OK)
	_refresh_view()


func launch() -> void:
	if _busy:
		return
	var entry: InstalledVersion = state.current
	var version_dir: String = ""
	if entry != null:
		version_dir = ProjectSettings.globalize_path(_installer.version_dir(entry.tag))
	var command: LaunchCommand = LauncherLogic.build_launch_command(entry, version_dir)
	if not command.error.is_empty():
		_set_status(command.error, COLOR_ERROR)
		return
	var pid: int = OS.create_process(command.path, command.args)
	if pid <= 0:
		_set_status("Не удалось запустить редактор.", COLOR_ERROR)
		return
	_set_status("Редактор %s запущен." % entry.display_name(), COLOR_OK)
	if state.close_on_launch:
		get_tree().quit()

# --- View -----------------------------------------------------------------------------------


func _refresh_view() -> void:
	if state.current == null:
		installed_label.text = "Установлено: ничего"
	else:
		var mode: String = "быстрый режим" if state.current.kind == LauncherConfig.KIND_PCK else "полная сборка"
		installed_label.text = "Установлено: %s (%s)" % [state.current.display_name(), mode]

	if latest == null:
		latest_label.text = "Доступно: —" if _checked else "Доступно: неизвестно"
		notes_view.text = ""
	else:
		var suffix: String = " (тестовая)" if latest.prerelease else ""
		latest_label.text = "Доступно: %s%s" % [latest.tag, suffix]
		var notes: String = latest.body.strip_edges()
		notes_view.text = notes if not notes.is_empty() else NO_NOTES_TEXT

	var has_update_notice: bool = LauncherLogic.is_launcher_update_available(latest_meta)
	launcher_notice.visible = has_update_notice
	if has_update_notice:
		launcher_notice_label.text = (
			"Вышел новый лаунчер %s (у вас %s). Скачайте его со страницы релиза."
			% [latest_meta.launcher_version, LauncherConfig.LAUNCHER_VERSION]
		)

	if latest == null:
		install_button.text = "Установить"
	elif state.current == null:
		install_button.text = "Установить %s" % latest.tag
	elif state.current.tag == latest.tag:
		install_button.text = "Переустановить"
	else:
		install_button.text = "Обновить до %s" % latest.tag

	rollback_button.visible = state.can_rollback()
	if state.can_rollback():
		rollback_button.text = "Откатить на %s" % state.previous.display_name()
	_update_buttons()


func _update_buttons() -> void:
	launch_button.disabled = _busy or state.current == null
	install_button.disabled = _busy or latest == null
	rollback_button.disabled = _busy
	refresh_button.disabled = _busy
	channel_check.disabled = _busy


func _set_busy(value: bool) -> void:
	_busy = value
	_update_buttons()


func _set_status(text: String, color: Color) -> void:
	status_label.text = text
	status_label.add_theme_color_override("font_color", color)

# --- Signals --------------------------------------------------------------------------------


func _on_progress_changed(fraction: float, text: String) -> void:
	progress_bar.value = fraction * 100.0
	_set_status(text, COLOR_TEXT)


func _on_channel_toggled(pressed: bool) -> void:
	state.channel = LauncherConfig.CHANNEL_DEV if pressed else LauncherConfig.CHANNEL_STABLE
	_save_settings()
	if _checked:
		_select_latest(true)


func _on_close_toggled(pressed: bool) -> void:
	state.close_on_launch = pressed
	_save_settings()


func _on_open_releases_page() -> void:
	var url: String = latest.html_url if latest != null and not latest.html_url.is_empty() else LauncherConfig.RELEASES_PAGE_URL
	if OS.shell_open(url) != OK:
		_set_status("Откройте вручную: %s" % url, COLOR_TEXT)


func _save_settings() -> void:
	if state.save_to(_installer.state_path()) != OK:
		_set_status("Не удалось сохранить настройки лаунчера.", COLOR_ERROR)

# --- Construction ---------------------------------------------------------------------------


func _build_theme() -> Theme:
	var built: Theme = Theme.new()
	built.default_font_size = FONT_SIZE
	var empty: StyleBoxEmpty = StyleBoxEmpty.new()
	for type_name: String in ["Button", "CheckBox", "CheckButton", "RichTextLabel"]:
		built.set_stylebox("focus", type_name, empty)
	built.set_stylebox("normal", "Button", _box(COLOR_CARD.lightened(0.08)))
	built.set_stylebox("hover", "Button", _box(COLOR_CARD.lightened(0.18)))
	built.set_stylebox("pressed", "Button", _box(COLOR_ACCENT))
	built.set_stylebox("disabled", "Button", _box(COLOR_CARD))
	for state_name: String in ["normal", "pressed", "hover", "hover_pressed", "disabled"]:
		built.set_stylebox(state_name, "CheckBox", empty)
	built.set_color("font_color", "Label", COLOR_TEXT)
	built.set_color("default_color", "RichTextLabel", COLOR_TEXT)
	built.set_stylebox("normal", "RichTextLabel", _box(COLOR_CARD))
	built.set_stylebox("background", "ProgressBar", _box(COLOR_CARD))
	built.set_stylebox("fill", "ProgressBar", _box(COLOR_ACCENT))
	return built


func _box(color: Color) -> StyleBoxFlat:
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(6)
	box.content_margin_left = 16.0
	box.content_margin_right = 16.0
	box.content_margin_top = 10.0
	box.content_margin_bottom = 10.0
	return box


func _build_ui() -> void:
	var background: ColorRect = ColorRect.new()
	background.color = COLOR_BG
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(background)

	var margin: MarginContainer = MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side: String in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		margin.add_theme_constant_override(side, 24)
	add_child(margin)

	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	margin.add_child(column)

	var title: Label = Label.new()
	title.text = "Eva Creator"
	title.add_theme_font_size_override("font_size", 34)
	column.add_child(title)
	var subtitle: Label = Label.new()
	subtitle.text = "Лаунчер %s — установка и обновление редактора" % LauncherConfig.LAUNCHER_VERSION
	subtitle.add_theme_color_override("font_color", COLOR_MUTED)
	column.add_child(subtitle)

	installed_label = _add_label(column, "InstalledLabel")
	latest_label = _add_label(column, "LatestLabel")

	channel_check = CheckButton.new()
	channel_check.name = "ChannelCheck"
	channel_check.text = "Показывать тестовые версии (dev)"
	channel_check.focus_mode = Control.FOCUS_NONE
	var _c1: int = channel_check.toggled.connect(_on_channel_toggled)
	column.add_child(channel_check)

	var notes_title: Label = Label.new()
	notes_title.text = "Что нового:"
	notes_title.add_theme_color_override("font_color", COLOR_MUTED)
	column.add_child(notes_title)
	notes_view = RichTextLabel.new()
	notes_view.name = "NotesView"
	notes_view.bbcode_enabled = false
	notes_view.selection_enabled = true
	notes_view.focus_mode = Control.FOCUS_NONE
	notes_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	notes_view.custom_minimum_size = Vector2(0.0, 120.0)
	column.add_child(notes_view)

	launcher_notice = HBoxContainer.new()
	launcher_notice.name = "LauncherNotice"
	launcher_notice.visible = false
	launcher_notice.add_theme_constant_override("separation", 12)
	column.add_child(launcher_notice)
	launcher_notice_label = _add_label(launcher_notice, "LauncherNoticeLabel")
	launcher_notice_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	launcher_notice_label.add_theme_color_override("font_color", Color("#f0b429"))
	var notice_button: Button = _add_button(
		launcher_notice,
		"OpenReleasesButton",
		"Открыть страницу",
	)
	var _c2: int = notice_button.pressed.connect(_on_open_releases_page)

	status_label = _add_label(column, "StatusLabel")
	progress_bar = ProgressBar.new()
	progress_bar.name = "ProgressBar"
	progress_bar.custom_minimum_size = Vector2(0.0, 28.0)
	progress_bar.visible = false
	column.add_child(progress_bar)

	var buttons: HBoxContainer = HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 12)
	column.add_child(buttons)
	launch_button = _add_button(buttons, "LaunchButton", "Запустить")
	launch_button.add_theme_stylebox_override("normal", _box(COLOR_ACCENT))
	launch_button.add_theme_stylebox_override("hover", _box(COLOR_ACCENT.lightened(0.15)))
	var _c3: int = launch_button.pressed.connect(launch)
	install_button = _add_button(buttons, "InstallButton", "Установить")
	var _c4: int = install_button.pressed.connect(install_latest)
	rollback_button = _add_button(buttons, "RollbackButton", "Откатить")
	var _c5: int = rollback_button.pressed.connect(rollback)
	refresh_button = _add_button(buttons, "RefreshButton", "Проверить обновления")
	var _c6: int = refresh_button.pressed.connect(check_updates)

	close_check = CheckBox.new()
	close_check.name = "CloseCheck"
	close_check.text = "Закрывать лаунчер после запуска редактора"
	close_check.focus_mode = Control.FOCUS_NONE
	var _c7: int = close_check.toggled.connect(_on_close_toggled)
	column.add_child(close_check)


func _add_label(parent: Control, node_name: String) -> Label:
	var label: Label = Label.new()
	label.name = node_name
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(label)
	return label


func _add_button(parent: Control, node_name: String, text: String) -> Button:
	var button: Button = Button.new()
	button.name = node_name
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2(0.0, 52.0)
	parent.add_child(button)
	return button
