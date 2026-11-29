class_name LauncherInstaller
extends Node
## Downloads, verifies (SHA256) and installs one release into <base_dir>/versions/<tag>/.

signal progress_changed(fraction: float, text: String)

var base_dir: String = "user://"
var platform: String = LauncherLogic.current_platform()
var engine_version: String = LauncherLogic.engine_version()
## Engine binary copied next to a downloaded .pck (the launcher itself is a stock export template).
var runner_source: String = OS.get_executable_path()

var _http: LauncherHttp = null
var _asset_label: String = ""


func _init() -> void:
	_http = LauncherHttp.new()
	_http.name = "Http"
	add_child(_http)
	var _conn: int = _http.download_progress.connect(_on_download_progress)


func versions_dir() -> String:
	return base_dir.path_join(LauncherConfig.VERSIONS_DIR)


func state_path() -> String:
	return base_dir.path_join(LauncherConfig.STATE_FILE)


func version_dir(tag: String) -> String:
	return versions_dir().path_join(tag)


func http() -> LauncherHttp:
	return _http


## Fetches release-meta.json without verification (used only for the launcher update notice).
func fetch_meta(release: ReleaseInfo) -> ReleaseMeta:
	if not release.has_asset(LauncherConfig.META_ASSET):
		return null
	var response: HttpResponse = await _http.get_url(
		release.asset_url(LauncherConfig.META_ASSET),
		LauncherConfig.ACCEPT_BINARY,
	)
	if not LauncherLogic.describe_http_error(response, Time.get_unix_time_from_system()).is_empty():
		return null
	var meta: ReleaseMeta = ReleaseMeta.parse(
		LauncherLogic.strip_bom(response.body.get_string_from_utf8())
	)
	return meta if meta.error.is_empty() else null


func install(release: ReleaseInfo, state: LauncherState) -> InstallOutcome:
	if platform.is_empty():
		return InstallOutcome.failed("Эта операционная система не поддерживается.")
	if not LauncherLogic.is_safe_relative_path(release.tag) or release.tag.begins_with("."):
		return InstallOutcome.failed("Некорректное имя релиза: %s" % release.tag)
	if (
		not release.has_asset(LauncherConfig.META_ASSET)
		or not release.has_asset(LauncherConfig.SUMS_ASSET)
	):
		return InstallOutcome.failed("В релизе %s нет файлов для лаунчера." % release.tag)

	_emit(0.02, "Загрузка описания релиза…")
	var meta_response: HttpResponse = await _http.get_url(
		release.asset_url(LauncherConfig.META_ASSET),
		LauncherConfig.ACCEPT_BINARY,
	)
	var http_error: String = LauncherLogic.describe_http_error(
		meta_response,
		Time.get_unix_time_from_system(),
	)
	if not http_error.is_empty():
		return InstallOutcome.failed(http_error)
	var sums_response: HttpResponse = await _http.get_url(
		release.asset_url(LauncherConfig.SUMS_ASSET),
		LauncherConfig.ACCEPT_BINARY,
	)
	http_error = LauncherLogic.describe_http_error(sums_response, Time.get_unix_time_from_system())
	if not http_error.is_empty():
		return InstallOutcome.failed(http_error)

	var sums: Dictionary[String, String] = LauncherLogic.parse_sha256sums(
		sums_response.body.get_string_from_utf8(),
	)
	if sums.is_empty():
		return InstallOutcome.failed("Файл контрольных сумм SHA256SUMS пуст или повреждён.")
	if LauncherLogic.sha256_bytes(meta_response.body) != sums.get(LauncherConfig.META_ASSET, ""):
		return InstallOutcome.failed(
			"Контрольная сумма release-meta.json не совпадает. Попробуйте позже."
		)
	var meta: ReleaseMeta = ReleaseMeta.parse(
		LauncherLogic.strip_bom(meta_response.body.get_string_from_utf8()),
	)
	if not meta.error.is_empty():
		return InstallOutcome.failed(meta.error)
	if meta.tag != release.tag:
		return InstallOutcome.failed(
			"release-meta.json относится к другому релизу (%s)." % meta.tag
		)

	var kind: String = LauncherLogic.choose_install_kind(meta, engine_version)
	var asset: String = LauncherLogic.install_asset_name(meta, kind, platform)
	if (
		asset.is_empty() or not release.has_asset(asset)
		or not LauncherLogic.is_safe_relative_path(asset)
	):
		return InstallOutcome.failed("В релизе нет сборки для этой системы.")
	var expected: String = sums.get(asset, "")
	if expected.is_empty():
		return InstallOutcome.failed("Для файла %s нет контрольной суммы." % asset)

	var download_dir: String = versions_dir().path_join(LauncherConfig.DOWNLOAD_DIR)
	if not LauncherFs.remove_recursive(download_dir) or not LauncherFs.ensure_dir(download_dir):
		return InstallOutcome.failed("Не удалось подготовить папку загрузки.")
	var downloaded: String = download_dir.path_join(asset)
	_asset_label = "Загрузка %s" % asset
	_emit(0.05, _asset_label + "…")
	var file_response: HttpResponse = await _http.get_url(
		release.asset_url(asset),
		LauncherConfig.ACCEPT_BINARY,
		downloaded,
	)
	_asset_label = ""
	http_error = LauncherLogic.describe_http_error(file_response, Time.get_unix_time_from_system())
	if not http_error.is_empty():
		var _cleaned: bool = LauncherFs.remove_recursive(download_dir)
		return InstallOutcome.failed(http_error)

	_emit(0.92, "Проверка контрольной суммы…")
	if not LauncherLogic.verify_sha256(downloaded, expected):
		var _removed: bool = LauncherFs.remove_recursive(download_dir)
		return InstallOutcome.failed(
			"Загруженный файл повреждён (SHA256 не совпадает) и удалён. Попробуйте ещё раз.",
		)

	_emit(0.95, "Установка…")
	var staging: String = versions_dir().path_join(LauncherConfig.STAGING_PREFIX + release.tag)
	var placed: InstallOutcome = _place(kind, downloaded, staging)
	var _tmp_cleaned: bool = LauncherFs.remove_recursive(download_dir)
	if not placed.ok:
		var _staging_cleaned: bool = LauncherFs.remove_recursive(staging)
		return placed

	var final_dir: String = version_dir(release.tag)
	if (
		not LauncherFs.remove_recursive(final_dir)
		or DirAccess.rename_absolute(staging, final_dir) != OK
	):
		var _failed_cleanup: bool = LauncherFs.remove_recursive(staging)
		return InstallOutcome.failed("Не удалось сохранить версию на диск.")

	var entry: InstalledVersion = InstalledVersion.create(
		release.tag,
		meta.version,
		kind,
		placed.entry.launch_file,
		meta.godot_version,
	)
	var _dropped: PackedStringArray = state.record_install(entry)
	prune_versions(state)
	if state.save_to(state_path()) != OK:
		return InstallOutcome.failed(
			"Версия установлена, но не удалось сохранить настройки лаунчера."
		)
	_emit(1.0, "Готово.")
	var outcome: InstallOutcome = InstallOutcome.new()
	outcome.ok = true
	outcome.entry = entry
	outcome.meta = meta
	return outcome


## Removes version directories not referenced by the state (keeps current + previous).
## With `include_temp` also drops leftovers of interrupted installs (.download, .staging-*).
func prune_versions(state: LauncherState, include_temp: bool = false) -> void:
	var root: String = versions_dir()
	if not DirAccess.dir_exists_absolute(root):
		return
	if include_temp:
		for dir_name: String in LauncherFs.list_dirs(root):
			if (
				dir_name.begins_with(".")
				and not LauncherFs.remove_recursive(root.path_join(dir_name))
			):
				push_warning("Could not remove temporary directory: %s" % dir_name)
	for tag: String in LauncherLogic.stale_version_dirs(LauncherFs.list_dirs(root), state):
		if not LauncherFs.remove_recursive(root.path_join(tag)):
			push_warning("Could not remove old version directory: %s" % tag)


func cancel() -> void:
	if _http != null:
		_http.cancel()


func _place(kind: String, downloaded: String, staging: String) -> InstallOutcome:
	if not LauncherFs.remove_recursive(staging) or not LauncherFs.ensure_dir(staging):
		return InstallOutcome.failed("Не удалось подготовить папку установки.")
	var outcome: InstallOutcome = InstallOutcome.new()
	outcome.entry = InstalledVersion.new()
	if kind == LauncherConfig.KIND_PCK:
		var runner: String = LauncherLogic.runner_binary_name(runner_source)
		var runner_path: String = staging.path_join(runner)
		if DirAccess.copy_absolute(runner_source, runner_path) != OK:
			return InstallOutcome.failed("Не удалось подготовить файл запуска редактора.")
		if not _make_executable(runner_path):
			return InstallOutcome.failed("Не удалось сделать файл редактора исполняемым.")
		if DirAccess.rename_absolute(downloaded, LauncherLogic.runner_pck_path(runner_path)) != OK:
			return InstallOutcome.failed("Не удалось переместить загруженный файл.")
		outcome.entry.launch_file = runner
		outcome.ok = true
		return outcome
	var extract_error: String = LauncherFs.extract_archive(downloaded, staging)
	if not extract_error.is_empty():
		return InstallOutcome.failed(extract_error)
	var binary: String = LauncherFs.find_binary(staging, platform)
	if binary.is_empty():
		return InstallOutcome.failed("В архиве не найден исполняемый файл редактора.")
	if not _make_executable(staging.path_join(binary)):
		return InstallOutcome.failed("Не удалось сделать файл редактора исполняемым.")
	outcome.entry.launch_file = binary
	outcome.ok = true
	return outcome


func _make_executable(path: String) -> bool:
	if platform != LauncherConfig.PLATFORM_LINUX:
		return true
	var mode: int = (
		FileAccess.UNIX_READ_OWNER | FileAccess.UNIX_WRITE_OWNER
		| FileAccess.UNIX_EXECUTE_OWNER | FileAccess.UNIX_READ_GROUP | FileAccess.UNIX_EXECUTE_GROUP
		| FileAccess.UNIX_READ_OTHER | FileAccess.UNIX_EXECUTE_OTHER
	)
	return FileAccess.set_unix_permissions(ProjectSettings.globalize_path(path), mode) == OK


func _emit(fraction: float, text: String) -> void:
	progress_changed.emit(clampf(fraction, 0.0, 1.0), text)


func _on_download_progress(downloaded: int, total: int) -> void:
	if _asset_label.is_empty():
		return
	var mb_done: float = downloaded / 1048576.0
	if total > 0:
		var ratio: float = float(downloaded) / float(total)
		_emit(
			0.05 + 0.85 * ratio,
			"%s: %.1f из %.1f МБ" % [_asset_label, mb_done, total / 1048576.0],
		)
	else:
		_emit(0.05, "%s: %.1f МБ" % [_asset_label, mb_done])
