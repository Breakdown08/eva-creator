class_name LauncherShortcut
extends RefCounted
## Linux application-menu entry for the launcher (freedesktop Desktop Entry + hicolor icons).
## Writes and removes only its own files under $XDG_DATA_HOME (default ~/.local/share):
## applications/eva-creator.desktop and icons/hicolor/<size>x<size>/apps/eva-creator.png.

const APP_ID: String = "eva-creator"
const ICON_SIZES: Array[int] = [16, 32, 48, 64, 128, 256, 512]
const ICON_SOURCE: String = "res://assets/icons/eva-creator-%d.png"
const PNG_SIGNATURE_HEX: String = "89504e470d0a1a0a"
## WM_CLASS class of the launcher window (Godot uses application/config/name), so the panel
## groups the running launcher under this entry.
const WM_CLASS: String = "Eva Creator Launcher"
const TMP_SUFFIX: String = ".tmp"


## $XDG_DATA_HOME when it is an absolute path (the spec ignores relative values), otherwise
## $HOME/.local/share. Returns "" when neither is usable.
static func data_home(home: String, xdg_data_home: String) -> String:
	if xdg_data_home.begins_with("/"):
		return xdg_data_home.simplify_path()
	if home.begins_with("/"):
		return home.simplify_path().path_join(".local/share")
	return ""


static func default_data_home() -> String:
	return data_home(OS.get_environment("HOME"), OS.get_environment("XDG_DATA_HOME"))


static func desktop_path(data_dir: String) -> String:
	return data_dir.path_join("applications").path_join(APP_ID + ".desktop")


static func icon_path(data_dir: String, size: int) -> String:
	return data_dir.path_join("icons/hicolor/%dx%d/apps/%s.png" % [size, size, APP_ID])


## All files this module may create, in the order they are written.
static func own_files(data_dir: String) -> PackedStringArray:
	var files: PackedStringArray = PackedStringArray()
	for size: int in ICON_SIZES:
		var _icon: bool = files.append(icon_path(data_dir, size))
	var _desktop: bool = files.append(desktop_path(data_dir))
	return files


## One Exec argument quoted by the Desktop Entry rules: inside double quotes `"`, `` ` ``, `$`
## and `\` are backslash-escaped; the string-value escape is applied on top, so every backslash
## is doubled again ("\\$" for `$`, "\\\\" for `\`); `%` becomes "%%" (not a field code).
static func quote_exec_arg(arg: String) -> String:
	var quoted: String = (
		arg.replace("\\", "\\\\").replace("\"", "\\\"").replace("`", "\\`").replace("$", "\\$")
	)
	return ("\"" + quoted + "\"").replace("\\", "\\\\").replace("%", "%%")


## A path that can be written into Exec: absolute, without control characters.
static func is_valid_exec_path(path: String) -> bool:
	if not path.begins_with("/"):
		return false
	for i: int in range(path.length()):
		var code: int = path.unicode_at(i)
		if code < 0x20 or code == 0x7F:
			return false
	return true


static func desktop_entry(exec_path: String) -> String:
	var lines: PackedStringArray = PackedStringArray(
		[
			"[Desktop Entry]",
			"Type=Application",
			"Version=1.5",
			"Name=Eva Creator",
			"GenericName=Branching Dialogue Editor",
			"Comment=Install, update and launch Eva Creator",
			"Comment[ru]=Установка, обновление и запуск Eva Creator",
			"Exec=" + quote_exec_arg(exec_path),
			"Icon=" + APP_ID,
			"Terminal=false",
			"Categories=Development;",
			"Keywords=story;dialogue;narrative;branching;",
			"StartupWMClass=" + WM_CLASS,
		],
	)
	return "\n".join(lines) + "\n"


static func is_installed(data_dir: String) -> bool:
	return FileAccess.file_exists(desktop_path(data_dir))


## Writes (or replaces) the icons and then the desktop entry, each file atomically. Returns ""
## or a user-facing error.
static func install(data_dir: String, exec_path: String) -> String:
	if not data_dir.begins_with("/"):
		return "Не найдена папка меню приложений (HOME не задан)."
	if not is_valid_exec_path(exec_path):
		return "Недопустимый путь к лаунчеру: %s" % exec_path.c_escape()
	for size: int in ICON_SIZES:
		var icon: PackedByteArray = FileAccess.get_file_as_bytes(ICON_SOURCE % size)
		if icon.slice(0, 8).hex_encode() != PNG_SIGNATURE_HEX:
			return "В лаунчере нет иконки %d px." % size
		if not write_atomic(icon_path(data_dir, size), icon):
			return "Не удалось записать иконку: %s" % icon_path(data_dir, size)
	if not write_atomic(desktop_path(data_dir), desktop_entry(exec_path).to_utf8_buffer()):
		return "Не удалось записать ярлык: %s" % desktop_path(data_dir)
	return ""


## Rewrites an existing entry whose content is outdated (e.g. the launcher was moved). Does
## nothing when the entry is absent: the user may have removed it on purpose.
static func refresh(data_dir: String, exec_path: String) -> String:
	if not is_installed(data_dir):
		return ""
	if FileAccess.get_file_as_string(desktop_path(data_dir)) == desktop_entry(exec_path):
		return ""
	return install(data_dir, exec_path)


## Removes the desktop entry first, then the icons. Directories stay. Returns "" or an error.
static func remove(data_dir: String) -> String:
	if not data_dir.begins_with("/"):
		return ""
	var files: PackedStringArray = own_files(data_dir)
	files.reverse()
	var failed: PackedStringArray = PackedStringArray()
	for path: String in files:
		for candidate: String in [path, path + TMP_SUFFIX]:
			var present: bool = FileAccess.file_exists(candidate) or LauncherFs.is_link(candidate)
			if present and DirAccess.remove_absolute(candidate) != OK:
				var _failed: bool = failed.append(candidate)
	if failed.is_empty():
		return ""
	return "Не удалось удалить ярлык: %s" % ", ".join(failed)


## Writes `<path>.tmp`, checks it by reading it back and renames it over `path` (a symlink at
## `path` is replaced, never followed).
static func write_atomic(path: String, data: PackedByteArray) -> bool:
	if not LauncherFs.ensure_dir(path.get_base_dir()):
		return false
	var tmp: String = path + TMP_SUFFIX
	if (
		LauncherFs.write_bytes(tmp, data) and FileAccess.get_file_as_bytes(tmp) == data
		and DirAccess.rename_absolute(tmp, path) == OK
	):
		return true
	if FileAccess.file_exists(tmp):
		var _removed: Error = DirAccess.remove_absolute(tmp)
	return false
