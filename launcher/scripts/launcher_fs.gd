class_name LauncherFs
extends RefCounted
## File system helpers (work with both user:// and absolute paths).

const ZIP_UNREADABLE: String = "?"
const ZIP_EOCD_SIGNATURE: int = 0x06054b50
const ZIP_CENTRAL_SIGNATURE: int = 0x02014b50
const ZIP_EOCD_SIZE: int = 22
const ZIP_CENTRAL_HEADER_SIZE: int = 46
const ZIP_HOST_UNIX: int = 3
const UNIX_TYPE_MASK: int = 0xF000
const UNIX_TYPE_SYMLINK: int = 0xA000


static func ensure_dir(path: String) -> bool:
	if DirAccess.dir_exists_absolute(path):
		return true
	return DirAccess.make_dir_recursive_absolute(path) == OK


## True when `path` lies strictly inside `root` and no component between them is a symlink.
static func is_inside(path: String, root: String) -> bool:
	var abs_root: String = ProjectSettings.globalize_path(root).simplify_path().trim_suffix("/")
	var abs_path: String = ProjectSettings.globalize_path(path).simplify_path()
	if abs_root.is_empty() or not abs_path.begins_with(abs_root + "/"):
		return false
	var current: String = abs_root
	for part: String in abs_path.substr(abs_root.length() + 1).split("/", false):
		if part == "." or part == "..":
			return false
		current = current.path_join(part)
		if current != abs_path and is_link(current):
			return false
	return true


static func is_link(path: String) -> bool:
	var parent: DirAccess = DirAccess.open(path.get_base_dir())
	return parent != null and parent.is_link(path.get_file())


## Deletes a file, link or directory tree strictly inside `root`. Never follows symlinks:
## a link is removed itself, its target is left alone. Returns true when nothing is left.
static func remove_tree(path: String, root: String) -> bool:
	if not is_inside(path, root):
		push_warning("Refusing to delete outside of %s: %s" % [root, path])
		return false
	return _remove_no_follow(ProjectSettings.globalize_path(path))


static func _remove_no_follow(path: String) -> bool:
	if is_link(path) or FileAccess.file_exists(path):
		return DirAccess.remove_absolute(path) == OK
	if not DirAccess.dir_exists_absolute(path):
		return true
	var dir: DirAccess = DirAccess.open(path)
	if dir == null:
		return false
	dir.include_hidden = true
	var ok: bool = true
	for file_name: String in dir.get_files():
		if not _remove_no_follow(path.path_join(file_name)):
			ok = false
	for dir_name: String in dir.get_directories():
		if not _remove_no_follow(path.path_join(dir_name)):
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


## First symlink found under `root` (relative path), or "" when there is none.
static func find_link(root: String, prefix: String = "") -> String:
	var dir: DirAccess = DirAccess.open(root)
	if dir == null:
		return ""
	dir.include_hidden = true
	var names: PackedStringArray = dir.get_files()
	names.append_array(dir.get_directories())
	for entry: String in names:
		var full: String = root.path_join(entry)
		if dir.is_link(entry):
			return prefix.path_join(entry)
		if DirAccess.dir_exists_absolute(full):
			var nested: String = find_link(full, prefix.path_join(entry))
			if not nested.is_empty():
				return nested
	return ""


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
	var link_entry: String = zip_symlink_entry(archive)
	if link_entry == ZIP_UNREADABLE:
		return "Не удалось прочитать архив."
	if not link_entry.is_empty():
		return "Архив содержит недопустимую ссылку: %s" % link_entry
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


## Name of the first symlink entry in a .zip (Unix mode in the central directory), "" when there
## is none, ZIP_UNREADABLE when the archive cannot be parsed. ZIPReader itself never creates links;
## this rejects archives that were meant to contain them.
static func zip_symlink_entry(archive: String) -> String:
	var file: FileAccess = FileAccess.open(archive, FileAccess.READ)
	if file == null:
		return ZIP_UNREADABLE
	var length: int = file.get_length()
	var tail_length: int = mini(length, ZIP_EOCD_SIZE + 0xFFFF)
	file.seek(length - tail_length)
	var tail: PackedByteArray = file.get_buffer(tail_length)
	var eocd: int = -1
	for i: int in range(tail_length - ZIP_EOCD_SIZE, -1, -1):
		if tail.decode_u32(i) == ZIP_EOCD_SIGNATURE:
			eocd = i
			break
	if eocd < 0:
		return ZIP_UNREADABLE
	var count: int = tail.decode_u16(eocd + 10)
	var cd_size: int = tail.decode_u32(eocd + 12)
	var cd_offset: int = tail.decode_u32(eocd + 16)
	if cd_offset + cd_size > length:
		return ZIP_UNREADABLE
	file.seek(cd_offset)
	var central: PackedByteArray = file.get_buffer(cd_size)
	file.close()
	var pos: int = 0
	for _entry: int in range(count):
		if (
			pos + ZIP_CENTRAL_HEADER_SIZE > central.size()
			or central.decode_u32(pos) != ZIP_CENTRAL_SIGNATURE
		):
			return ZIP_UNREADABLE
		var host: int = central.decode_u16(pos + 4) >> 8
		var name_length: int = central.decode_u16(pos + 28)
		var extra_length: int = central.decode_u16(pos + 30)
		var comment_length: int = central.decode_u16(pos + 32)
		var mode: int = central.decode_u32(pos + 38) >> 16
		var start: int = pos + ZIP_CENTRAL_HEADER_SIZE
		if host == ZIP_HOST_UNIX and (mode & UNIX_TYPE_MASK) == UNIX_TYPE_SYMLINK:
			return central.slice(start, start + name_length).get_string_from_utf8()
		pos = start + name_length + extra_length + comment_length
	return ""


## Lists a .tar.gz and returns "" when it holds only regular files and directories with safe
## relative names, otherwise a user-facing error.
static func check_tar_entries(archive: String) -> String:
	var abs_archive: String = ProjectSettings.globalize_path(archive)
	var verbose: Array = []
	if OS.execute("tar", PackedStringArray(["-tvzf", abs_archive]), verbose, true) != 0:
		return "Не удалось прочитать архив."
	var names: Array = []
	if OS.execute("tar", PackedStringArray(["-tzf", abs_archive]), names) != 0:
		return "Не удалось прочитать архив."
	for chunk: Variant in verbose:
		for line: String in str(chunk).split("\n", false):
			var entry_type: String = line.left(1)
			if entry_type != "-" and entry_type != "d":
				return "Архив содержит недопустимую запись (ссылку или спецфайл): %s" % line.strip_edges()
	for chunk: Variant in names:
		for entry_name: String in str(chunk).split("\n", false):
			if not LauncherLogic.is_safe_relative_path(entry_name.trim_suffix("/")):
				return "Архив содержит недопустимый путь: %s" % entry_name
	return ""


## Extracts a .tar.gz with the system `tar` after checking its entries. Returns "" or an error.
static func extract_tar_gz(archive: String, dest: String) -> String:
	var entries_error: String = check_tar_entries(archive)
	if not entries_error.is_empty():
		return entries_error
	if not ensure_dir(dest):
		return "Не удалось создать папку для распаковки."
	var output: Array = []
	var args: PackedStringArray = PackedStringArray(
		[
			"-xzf",
			ProjectSettings.globalize_path(archive),
			"-C",
			ProjectSettings.globalize_path(dest),
			"--no-same-owner",
		],
	)
	var exit_code: int = OS.execute("tar", args, output, true)
	if exit_code != 0:
		return "Не удалось распаковать архив (tar, код %d)." % exit_code
	return ""


## Extracts a .zip or .tar.gz and rejects the result if any symlink ended up in `dest`.
static func extract_archive(archive: String, dest: String) -> String:
	var error: String = ""
	if archive.ends_with(".zip"):
		error = extract_zip(archive, dest)
	elif archive.ends_with(".tar.gz"):
		error = extract_tar_gz(archive, dest)
	else:
		return "Неизвестный формат архива: %s" % archive.get_file()
	if error.is_empty():
		var link: String = find_link(dest)
		if not link.is_empty():
			error = "Архив содержит недопустимую ссылку: %s" % link
	return error
