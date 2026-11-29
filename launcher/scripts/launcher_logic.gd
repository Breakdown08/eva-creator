class_name LauncherLogic
extends RefCounted
## Pure, network-free launcher decisions. Covered by tests/test_launcher_logic.gd.

enum InstallAction {
	NONE,
	INSTALL,
	UPDATE,
	REINSTALL,
	NEWER_INSTALLED,
}

const BOM_CODE: int = 0xFEFF
const SHA256_HEX_LENGTH: int = 64
const RUNNER_BASENAME: String = "eva-creator"
const OFFLINE_MESSAGE: String = "Нет подключения к интернету или GitHub недоступен. Можно запустить уже установленную версию."

# --- Releases -------------------------------------------------------------------------------


static func parse_releases(text: String) -> ReleaseList:
	var list: ReleaseList = ReleaseList.new()
	var data: Variant = LauncherJson.parse(text)
	if typeof(data) != TYPE_ARRAY:
		list.error = "GitHub вернул непонятный ответ. Попробуйте позже."
		return list
	var items: Array = data
	for item: Variant in items:
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var dict: Dictionary = item
		var info: ReleaseInfo = ReleaseInfo.from_api_dict(dict)
		if not info.tag.is_empty():
			list.releases.append(info)
	return list


static func releases_from_response(response: HttpResponse, now_unix: float) -> ReleaseList:
	var http_error: String = describe_http_error(response, now_unix)
	if not http_error.is_empty():
		var failed: ReleaseList = ReleaseList.new()
		failed.error = http_error
		return failed
	return parse_releases(strip_bom(response.body.get_string_from_utf8()))


## Latest installable release for the channel: stable skips prereleases, dev includes them.
static func select_latest(releases: Array[ReleaseInfo], channel: String) -> ReleaseInfo:
	var best: ReleaseInfo = null
	for info: ReleaseInfo in releases:
		if info.draft:
			continue
		if info.prerelease and channel != LauncherConfig.CHANNEL_DEV:
			continue
		if (
			not info.has_asset(LauncherConfig.META_ASSET)
			or not info.has_asset(LauncherConfig.SUMS_ASSET)
		):
			continue
		if best == null:
			best = info
			continue
		var cmp: int = compare_versions(info.tag, best.tag)
		if cmp > 0 or (cmp == 0 and info.published_at > best.published_at):
			best = info
	return best

# --- Versions -------------------------------------------------------------------------------


## Semantic version comparison ("v0.2.0" > "0.2.0-dev.3" > "0.1.10" > "0.1.9"). Returns -1, 0, 1.
static func compare_versions(a: String, b: String) -> int:
	var core_a: PackedInt64Array = _version_core(a)
	var core_b: PackedInt64Array = _version_core(b)
	for i: int in range(3):
		if core_a[i] != core_b[i]:
			return 1 if core_a[i] > core_b[i] else -1
	var suffix_a: String = _version_suffix(a)
	var suffix_b: String = _version_suffix(b)
	if suffix_a == suffix_b:
		return 0
	if suffix_a.is_empty():
		return 1
	if suffix_b.is_empty():
		return -1
	return clampi(suffix_a.naturalnocasecmp_to(suffix_b), -1, 1)


static func _version_body(version: String) -> String:
	var body: String = version.strip_edges()
	if body.begins_with("v") or body.begins_with("V"):
		body = body.substr(1)
	var plus: int = body.find("+")
	if plus >= 0:
		body = body.substr(0, plus)
	return body


static func _version_core(version: String) -> PackedInt64Array:
	var body: String = _version_body(version)
	var dash: int = body.find("-")
	if dash >= 0:
		body = body.substr(0, dash)
	var parts: PackedStringArray = body.split(".")
	var core: PackedInt64Array = PackedInt64Array([0, 0, 0])
	for i: int in range(mini(parts.size(), 3)):
		if parts[i].is_valid_int():
			core[i] = parts[i].to_int()
	return core


static func _version_suffix(version: String) -> String:
	var body: String = _version_body(version)
	var dash: int = body.find("-")
	return body.substr(dash + 1) if dash >= 0 else ""


## "4.7.2.stable.official" -> "4.7.2", "4.7" -> "4.7.0".
static func normalize_godot_version(version: String) -> String:
	var core: PackedInt64Array = _version_core(version)
	return "%d.%d.%d" % [core[0], core[1], core[2]]


static func engine_version() -> String:
	var info: Dictionary = Engine.get_version_info()
	var major: int = LauncherJson.get_int(info, "major")
	var minor: int = LauncherJson.get_int(info, "minor")
	var patch: int = LauncherJson.get_int(info, "patch")
	return "%d.%d.%d" % [major, minor, patch]


static func current_platform() -> String:
	match OS.get_name():
		"Linux":
			return LauncherConfig.PLATFORM_LINUX
		"Windows":
			return LauncherConfig.PLATFORM_WINDOWS
		_:
			return ""


static func is_launcher_update_available(meta: ReleaseMeta) -> bool:
	if meta == null or meta.launcher_version.is_empty():
		return false
	return compare_versions(meta.launcher_version, LauncherConfig.LAUNCHER_VERSION) > 0

# --- Labels ---------------------------------------------------------------------------------


## What the install button offers. A downgrade is never presented as an update.
static func install_action(current: InstalledVersion, latest: ReleaseInfo) -> InstallAction:
	if latest == null:
		return InstallAction.NONE
	if current == null:
		return InstallAction.INSTALL
	var cmp: int = compare_versions(current.tag, latest.tag)
	if current.tag == latest.tag or cmp == 0:
		return InstallAction.REINSTALL
	return InstallAction.NEWER_INSTALLED if cmp > 0 else InstallAction.UPDATE


static func install_button_text(action: InstallAction, latest_tag: String) -> String:
	match action:
		InstallAction.INSTALL:
			return "Установить %s" % latest_tag
		InstallAction.UPDATE:
			return "Обновить до %s" % latest_tag
		InstallAction.REINSTALL:
			return "Переустановить"
		InstallAction.NEWER_INSTALLED:
			return "Установлена новейшая версия"
		_:
			return "Установить"


## "Вернуться на" when the other kept version is newer, "Откатить на" when it is older.
static func rollback_button_text(state: LauncherState) -> String:
	if not state.can_rollback():
		return ""
	var verb: String = "Откатить на"
	if compare_versions(state.previous.tag, state.current.tag) > 0:
		verb = "Вернуться на"
	return "%s %s" % [verb, state.previous.display_name()]


## Minimal Markdown -> BBCode for release notes: headings, bold, italics, inline code, lists,
## links (text kept). Any BBCode in the source is escaped first.
static func markdown_to_bbcode(markdown: String) -> String:
	var bold: RegEx = RegEx.create_from_string("\\*\\*(.+?)\\*\\*|__(.+?)__")
	var italic: RegEx = RegEx.create_from_string("(?<![\\w*])\\*(?!\\s)(.+?)(?<!\\s)\\*(?![\\w*])")
	var code: RegEx = RegEx.create_from_string("`([^`]+)`")
	var link: RegEx = RegEx.create_from_string("\\[lb\\](.+?)\\[rb\\]\\(([^)\\s]+)\\)")
	var heading: RegEx = RegEx.create_from_string("^(#{1,6})\\s+(.*)$")
	var bullet: RegEx = RegEx.create_from_string("^(\\s*)[-*+]\\s+(.*)$")
	var code_mark: String = String.chr(1)
	var open_mark: String = String.chr(2)
	var lines: PackedStringArray = PackedStringArray()
	for raw_line: String in strip_bom(markdown).replace("\r", "").split("\n"):
		var line: String = raw_line.replace("[", open_mark).replace("]", "[rb]").replace(
			open_mark,
			"[lb]",
		)
		line = link.sub(line, "$1", true)
		var codes: PackedStringArray = PackedStringArray()
		for found: RegExMatch in code.search_all(line):
			var _kept: bool = codes.append(found.get_string(1))
		line = code.sub(line, code_mark, true)
		line = bold.sub(line, "[b]$1$2[/b]", true)
		line = italic.sub(line, "[i]$1[/i]", true)
		for kept: String in codes:
			var at: int = line.find(code_mark)
			if at >= 0:
				line = line.substr(0, at) + "[code]%s[/code]" % kept + line.substr(at + 1)
		var heading_match: RegExMatch = heading.search(line)
		var bullet_match: RegExMatch = bullet.search(line)
		if heading_match != null:
			var size: int = 26 if heading_match.get_string(1).length() <= 2 else 22
			line = "[font_size=%d][b]%s[/b][/font_size]" % [size, heading_match.get_string(2)]
		elif bullet_match != null:
			var depth: int = floori(bullet_match.get_string(1).length() / 2.0)
			line = "%s• %s" % ["    ".repeat(depth), bullet_match.get_string(2)]
		var _added: bool = lines.append(line)
	return "\n".join(lines).strip_edges()

# --- Install decisions ----------------------------------------------------------------------


## PCK-only update when the release was built with the launcher's own engine version.
static func choose_install_kind(meta: ReleaseMeta, p_engine_version: String) -> String:
	if meta.pck_asset.is_empty():
		return LauncherConfig.KIND_FULL
	if normalize_godot_version(meta.godot_version) == normalize_godot_version(p_engine_version):
		return LauncherConfig.KIND_PCK
	return LauncherConfig.KIND_FULL


static func install_asset_name(meta: ReleaseMeta, kind: String, platform: String) -> String:
	if kind == LauncherConfig.KIND_PCK:
		return meta.pck_asset
	return meta.platform_asset(platform)


## Rejects absolute paths, drive letters, backslashes and ".." components.
static func is_safe_relative_path(path: String) -> bool:
	if path.is_empty() or path.begins_with("/") or path.contains("\\") or path.contains(":"):
		return false
	for part: String in path.split("/"):
		if part == "..":
			return false
	return true


## Version directories that are no longer referenced by the state (temporary dirs excluded).
static func stale_version_dirs(
	existing: PackedStringArray,
	state: LauncherState,
) -> PackedStringArray:
	var keep: PackedStringArray = state.referenced_tags()
	var stale: PackedStringArray = PackedStringArray()
	for dir_name: String in existing:
		if dir_name.begins_with("."):
			continue
		if not keep.has(dir_name):
			var _added: bool = stale.append(dir_name)
	return stale

# --- Checksums ------------------------------------------------------------------------------


static func strip_bom(text: String) -> String:
	if not text.is_empty() and text.unicode_at(0) == BOM_CODE:
		return text.substr(1)
	return text


## Parses `sha256sum` output ("<hex>  <name>" or "<hex> *<name>"). Returns name -> lowercase hex.
static func parse_sha256sums(text: String) -> Dictionary[String, String]:
	var sums: Dictionary[String, String] = { }
	for raw_line: String in strip_bom(text).split("\n"):
		var line: String = raw_line.strip_edges()
		if line.is_empty() or line.begins_with("#"):
			continue
		var space: int = line.find(" ")
		if space != SHA256_HEX_LENGTH:
			continue
		var digest: String = line.substr(0, space).to_lower()
		if not digest.is_valid_hex_number(false):
			continue
		var file_name: String = line.substr(space).strip_edges()
		if file_name.begins_with("*"):
			file_name = file_name.substr(1)
		if not file_name.is_empty():
			sums[file_name] = digest
	return sums


static func sha256_bytes(data: PackedByteArray) -> String:
	var ctx: HashingContext = HashingContext.new()
	if ctx.start(HashingContext.HASH_SHA256) != OK:
		return ""
	if ctx.update(data) != OK:
		return ""
	return ctx.finish().hex_encode()


static func sha256_file(path: String) -> String:
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return ""
	var ctx: HashingContext = HashingContext.new()
	if ctx.start(HashingContext.HASH_SHA256) != OK:
		return ""
	var length: int = file.get_length()
	while file.get_position() < length:
		if ctx.update(file.get_buffer(1 << 16)) != OK:
			return ""
	file.close()
	return ctx.finish().hex_encode()


static func verify_sha256(path: String, expected: String) -> bool:
	if expected.length() != SHA256_HEX_LENGTH:
		return false
	return sha256_file(path) == expected.to_lower()

# --- Errors ---------------------------------------------------------------------------------


static func is_offline_result(result: int) -> bool:
	return result in [
		HTTPRequest.RESULT_CANT_RESOLVE,
		HTTPRequest.RESULT_CANT_CONNECT,
		HTTPRequest.RESULT_CONNECTION_ERROR,
		HTTPRequest.RESULT_NO_RESPONSE,
	]


## Human-readable Russian description of a failed request, or "" on success (2xx).
static func describe_http_error(response: HttpResponse, now_unix: float) -> String:
	if is_offline_result(response.result):
		return OFFLINE_MESSAGE
	match response.result:
		HTTPRequest.RESULT_SUCCESS:
			pass
		HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR:
			return "Не удалось установить защищённое соединение с GitHub. Проверьте дату и время на компьютере."
		HTTPRequest.RESULT_TIMEOUT:
			return "Сервер слишком долго не отвечает. Проверьте подключение и попробуйте ещё раз."
		HTTPRequest.RESULT_DOWNLOAD_FILE_CANT_OPEN, HTTPRequest.RESULT_DOWNLOAD_FILE_WRITE_ERROR:
			return "Не удалось записать файл на диск. Проверьте, есть ли свободное место."
		HTTPRequest.RESULT_REDIRECT_LIMIT_REACHED:
			return "GitHub перенаправил запрос слишком много раз. Попробуйте позже."
		_:
			return "Загрузка прервалась (ошибка сети %d). Попробуйте ещё раз." % response.result
	var code: int = response.code
	if code >= 200 and code < 300:
		return ""
	if code == 429 or (code == 403 and response.header_value("x-ratelimit-remaining") == "0"):
		var message: String = "GitHub временно ограничил число запросов с вашего адреса."
		var reset_raw: String = response.header_value("x-ratelimit-reset")
		if reset_raw.is_valid_int():
			var minutes: int = maxi(1, ceili((reset_raw.to_int() - now_unix) / 60.0))
			message += " Попробуйте снова примерно через %d мин." % minutes
		else:
			message += " Попробуйте снова через час."
		return message + " Установленную версию можно запускать."
	if code == 403:
		return "GitHub отказал в доступе (HTTP 403). Попробуйте позже."
	if code == 404:
		return "Файл релиза не найден на GitHub (HTTP 404)."
	if code >= 500:
		return "GitHub временно недоступен (HTTP %d). Попробуйте позже." % code
	return "Неожиданный ответ сервера (HTTP %d)." % code

# --- Launch ---------------------------------------------------------------------------------


## Every installed version directory is self-contained: either a full archive or a copy of the
## launcher's own engine binary next to the downloaded .pck (official export templates since
## Godot 4.6 refuse `--main-pack`, so the pck is picked up as `<binary basename>.pck`).
static func build_launch_command(entry: InstalledVersion, version_dir: String) -> LaunchCommand:
	var command: LaunchCommand = LaunchCommand.new()
	if entry == null:
		command.error = "Редактор ещё не установлен. Нажмите «Установить»."
		return command
	var target: String = version_dir.path_join(entry.launch_file)
	if not FileAccess.file_exists(target):
		command.error = "Файлы версии %s не найдены. Установите её заново." % entry.display_name()
		return command
	if entry.kind == LauncherConfig.KIND_PCK:
		var pck: String = runner_pck_path(target)
		if not FileAccess.file_exists(pck):
			command.error = "Файлы версии %s не найдены. Установите её заново." % entry.display_name()
			return command
	elif entry.kind != LauncherConfig.KIND_FULL:
		command.error = "Неизвестный тип установки «%s»." % entry.kind
		return command
	command.path = target
	return command


## Runner binary name for a pck-only install, keeping the launcher executable's extension.
static func runner_binary_name(executable_path: String) -> String:
	var extension: String = executable_path.get_file().get_extension()
	if extension.is_empty():
		return RUNNER_BASENAME
	return RUNNER_BASENAME + "." + extension


## The pck Godot loads automatically for a binary: same directory, same basename.
static func runner_pck_path(binary_path: String) -> String:
	var file_name: String = binary_path.get_file()
	var base: String = file_name.get_basename() if not file_name.get_extension().is_empty() else file_name
	return binary_path.get_base_dir().path_join(base + ".pck")
