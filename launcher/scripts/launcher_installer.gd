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
		return InstallOutcome.failed("Для этой платформы сборки нет.")
	var expected: String = sums.get(asset, "")
	if expected.is_empty():
		return InstallOutcome.failed("Для файла %s нет контрольной суммы." % asset)

	var download_dir: String = versions_dir().path_join(LauncherConfig.DOWNLOAD_DIR)
	if not _remove(download_dir) or not LauncherFs.ensure_dir(download_dir):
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
		var _cleaned: bool = _remove(download_dir)
		return InstallOutcome.failed(http_error)

	_emit(0.92, "Проверка контрольной суммы…")
	if not LauncherLogic.verify_sha256(downloaded, expected):
		var _removed: bool = _remove(download_dir)
		return InstallOutcome.failed(
			"Загруженный файл повреждён (SHA256 не совпадает) и удалён. Попробуйте ещё раз.",
		)

	_emit(0.95, "Установка…")
	var staging: String = versions_dir().path_join(LauncherConfig.STAGING_PREFIX + release.tag)
	var placed: InstallOutcome = _place(kind, downloaded, staging)
	var _tmp_cleaned: bool = _remove(download_dir)
	if not placed.ok:
		var _staging_cleaned: bool = _remove(staging)
		return placed

	var swap_error: String = _swap_in(staging, version_dir(release.tag))
	if not swap_error.is_empty():
		var _failed_cleanup: bool = _remove(staging)
		return InstallOutcome.failed(swap_error)

	var entry: InstalledVersion = InstalledVersion.create(
		release.tag,
		meta.version,
		kind,
		placed.entry.launch_file,
		meta.godot_version,
	)
	if commit_install(state, entry) != OK:
		return InstallOutcome.failed(
			"Версия установлена, но не удалось сохранить настройки лаунчера."
		)
	_emit(1.0, "Готово.")
	var outcome: InstallOutcome = InstallOutcome.new()
	outcome.ok = true
	outcome.entry = entry
	outcome.meta = meta
	return outcome


## Records a verified install in the state, saves it and deletes the version it displaced, but
## only when that version is trusted (the invariant: never delete a directory a trusted state did
## not reference). A first run or a recovered session trusts the versions it installed and saved
## itself, so several updates in one session keep only the current and previous versions.
func commit_install(state: LauncherState, entry: InstalledVersion) -> Error:
	var dropped: PackedStringArray = state.record_install(entry)
	clean_temp_dirs()
	for tag: String in dropped:
		if (
			state.can_prune(tag) and not state.referenced_tags().has(tag)
			and not _remove(version_dir(tag))
		):
			push_warning("Old version will stay on disk: %s" % tag)
	return state.save_to(state_path())


## Removes leftovers of interrupted installs (.download, .staging-*, .old-*). Version directories
## are never removed here; a failed removal (locked file on Windows) is retried next start.
func clean_temp_dirs() -> void:
	var root: String = versions_dir()
	if not DirAccess.dir_exists_absolute(root):
		return
	for dir_name: String in LauncherFs.list_dirs(root):
		if dir_name.begins_with(".") and not _remove(root.path_join(dir_name)):
			push_warning("Could not remove temporary directory: %s" % dir_name)


## Reconciles an untrusted state (from state.json.bak, a partly invalid or missing state.json)
## with the versions actually on disk: the newest installed version becomes current, the next
## one previous. Nothing is deleted. Returns true when current/previous changed.
func recover_state(state: LauncherState) -> bool:
	if state.trusted:
		return false
	var before: String = ",".join(state.referenced_tags())
	var found: Array[InstalledVersion] = []
	for tag: String in LauncherFs.list_dirs(versions_dir()):
		if tag.begins_with(".") or not LauncherLogic.is_safe_relative_path(tag):
			continue
		var entry: InstalledVersion = detect_install(tag)
		if entry != null:
			found.append(entry)
	found.sort_custom(
		func(a: InstalledVersion, b: InstalledVersion) -> bool:
			return LauncherLogic.compare_versions(a.tag, b.tag) > 0,
	)
	state.current = _merge_entry(found[0], state) if found.size() > 0 else null
	state.previous = _merge_entry(found[1], state) if found.size() > 1 else null
	return ",".join(state.referenced_tags()) != before


## Keeps metadata (engine version) known from the state for a version detected on disk.
func _merge_entry(detected: InstalledVersion, state: LauncherState) -> InstalledVersion:
	for known: InstalledVersion in [state.current, state.previous]:
		if known != null and known.tag == detected.tag and known.kind == detected.kind:
			detected.godot_version = known.godot_version
			detected.version = known.version
	return detected


## Recognises an installed version directory: runner + eva-creator.pck, or a full build.
func detect_install(tag: String) -> InstalledVersion:
	var dir: String = version_dir(tag)
	if LauncherFs.is_link(ProjectSettings.globalize_path(dir)):
		return null
	var runner: String = LauncherLogic.runner_binary_name(runner_source)
	var runner_path: String = dir.path_join(runner)
	if (
		FileAccess.file_exists(runner_path)
		and FileAccess.file_exists(LauncherLogic.runner_pck_path(runner_path))
	):
		return InstalledVersion.create(
			tag,
			tag.trim_prefix("v"),
			LauncherConfig.KIND_PCK,
			runner,
			"",
		)
	var binary: String = LauncherFs.find_binary(dir, platform)
	if (
		binary.is_empty()
		or not FileAccess.file_exists(LauncherLogic.runner_pck_path(dir.path_join(binary)))
	):
		return null
	return InstalledVersion.create(tag, tag.trim_prefix("v"), LauncherConfig.KIND_FULL, binary, "")


func cancel() -> void:
	if _http != null:
		_http.cancel()


func _place(kind: String, downloaded: String, staging: String) -> InstallOutcome:
	if not _remove(staging) or not LauncherFs.ensure_dir(staging):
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


func _remove(path: String) -> bool:
	return LauncherFs.remove_tree(path, base_dir)


## Moves the verified staging directory into place. An existing directory of the same version is
## first renamed aside (fails cleanly if a running editor locks it on Windows) and deleted only
## after the swap; if that delete fails, clean_temp_dirs() retries on the next start.
func _swap_in(staging: String, final_dir: String) -> String:
	var aside: String = ""
	if (
		DirAccess.dir_exists_absolute(final_dir)
		or LauncherFs.is_link(ProjectSettings.globalize_path(final_dir))
	):
		aside = versions_dir().path_join(
			".old-%s-%d" % [final_dir.get_file(), Time.get_ticks_usec()]
		)
		if DirAccess.rename_absolute(final_dir, aside) != OK:
			return "Эта версия сейчас используется. Закройте редактор и повторите установку."
	if DirAccess.rename_absolute(staging, final_dir) != OK:
		if not aside.is_empty() and DirAccess.rename_absolute(aside, final_dir) != OK:
			push_warning("Could not restore %s" % final_dir)
		return "Не удалось сохранить версию на диск."
	if not aside.is_empty() and not _remove(aside):
		push_warning("Old copy will be removed on next start: %s" % aside)
	return ""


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
