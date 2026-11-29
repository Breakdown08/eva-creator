class_name LauncherFs
extends RefCounted
## File system helpers (work with both user:// and absolute paths).


static func ensure_dir(path: String) -> bool:
	if DirAccess.dir_exists_absolute(path):
		return true
	return DirAccess.make_dir_recursive_absolute(path) == OK


## Deletes a directory tree, hidden entries included. Returns true when the path no longer exists.
static func remove_recursive(path: String) -> bool:
	if FileAccess.file_exists(path):
		return DirAccess.remove_absolute(path) == OK
	if not DirAccess.dir_exists_absolute(path):
		return true
	var dir: DirAccess = DirAccess.open(path)
	if dir == null:
		return false
	dir.include_hidden = true
	var ok: bool = true
	for file_name: String in dir.get_files():
		if DirAccess.remove_absolute(path.path_join(file_name)) != OK:
			ok = false
	for dir_name: String in dir.get_directories():
		if not remove_recursive(path.path_join(dir_name)):
			ok = false
	if DirAccess.remove_absolute(path) != OK:
		ok = false
	return ok


## Subdirectory names including hidden ones (DirAccess.get_directories_at() skips them).
static func list_dirs(path: String) -> PackedStringArray:
	var dir: DirAccess = DirAccess.open(path)
	if dir == null:
		return PackedStringArray()
	dir.include_hidden = true
	return dir.get_directories()


static func write_bytes(path: String, data: PackedByteArray) -> bool:
	if not ensure_dir(path.get_base_dir()):
		return false
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	var stored: bool = file.store_buffer(data)
	file.close()
	return stored


## Finds the editor binary inside an extracted archive; returns a path relative to `root`.
static func find_binary(root: String, platform: String, depth: int = 2) -> String:
	var suffix: String = ".x86_64" if platform == LauncherConfig.PLATFORM_LINUX else ".exe"
	var files: PackedStringArray = DirAccess.get_files_at(root)
	files.sort()
	for file_name: String in files:
		if file_name.ends_with(suffix) and not file_name.contains(".console."):
			return file_name
	if depth <= 0:
		return ""
	var dirs: PackedStringArray = DirAccess.get_directories_at(root)
	dirs.sort()
	for dir_name: String in dirs:
		var found: String = find_binary(root.path_join(dir_name), platform, depth - 1)
		if not found.is_empty():
			return dir_name.path_join(found)
	return ""


## Extracts a .zip with ZIPReader. Returns an empty string or a user-facing error.
static func extract_zip(archive: String, dest: String) -> String:
	var reader: ZIPReader = ZIPReader.new()
	if reader.open(archive) != OK:
		return "Не удалось открыть архив."
	var error: String = ""
	for entry: String in reader.get_files():
		if not LauncherLogic.is_safe_relative_path(entry.trim_suffix("/")):
			error = "Архив содержит недопустимый путь: %s" % entry
			break
		if entry.ends_with("/"):
			if not ensure_dir(dest.path_join(entry)):
				error = "Не удалось создать папку при распаковке."
				break
			continue
		if not write_bytes(dest.path_join(entry), reader.read_file(entry)):
			error = "Не удалось записать файл при распаковке: %s" % entry
			break
	var close_err: Error = reader.close()
	if error.is_empty() and close_err != OK:
		error = "Ошибка при закрытии архива."
	return error


## Extracts a .tar.gz with the system `tar`. Returns an empty string or a user-facing error.
static func extract_tar_gz(archive: String, dest: String) -> String:
	if not ensure_dir(dest):
		return "Не удалось создать папку для распаковки."
	var output: Array = []
	var args: PackedStringArray = PackedStringArray(
		[
			"-xzf",
			ProjectSettings.globalize_path(archive),
			"-C",
			ProjectSettings.globalize_path(dest),
		],
	)
	var exit_code: int = OS.execute("tar", args, output, true)
	if exit_code != 0:
		return "Не удалось распаковать архив (tar, код %d)." % exit_code
	return ""


static func extract_archive(archive: String, dest: String) -> String:
	if archive.ends_with(".zip"):
		return extract_zip(archive, dest)
	if archive.ends_with(".tar.gz"):
		return extract_tar_gz(archive, dest)
	return "Неизвестный формат архива: %s" % archive.get_file()
