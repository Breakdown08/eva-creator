class_name LauncherState
extends RefCounted
## Persistent launcher state (user://state.json): channel, settings, current and previous install.

const SCHEMA_VERSION: int = 1

var channel: String = LauncherConfig.CHANNEL_STABLE
var close_on_launch: bool = true
var current: InstalledVersion = null
var previous: InstalledVersion = null
## True when the state comes from a valid file or was produced by this session (install,
## rollback). Version directories are pruned only for a trusted state with a current version.
var trusted: bool = false
## state.json existed but neither it nor state.json.bak could be parsed.
var load_failed: bool = false


static func backup_path(path: String) -> String:
	return path + ".bak"


## Loads state.json, falling back to state.json.bak. Never throws away information silently:
## a broken file yields an untrusted empty state with `load_failed` set.
static func load_from(path: String) -> LauncherState:
	var primary: LauncherState = _parse_file(path)
	if primary != null:
		primary.trusted = true
		return primary
	var exists: bool = FileAccess.file_exists(path)
	if exists:
		push_warning("Launcher state is corrupted: %s" % path)
	var backup: LauncherState = _parse_file(backup_path(path))
	if backup != null:
		backup.trusted = true
		return backup
	var fresh: LauncherState = LauncherState.new()
	fresh.load_failed = exists
	return fresh


static func _parse_file(path: String) -> LauncherState:
	if not FileAccess.file_exists(path):
		return null
	var data: Variant = LauncherJson.parse(FileAccess.get_file_as_string(path))
	if typeof(data) != TYPE_DICTIONARY:
		return null
	var dict: Dictionary = data
	var state: LauncherState = LauncherState.new()
	var stored_channel: String = LauncherJson.get_str(
		dict,
		"channel",
		LauncherConfig.CHANNEL_STABLE,
	)
	if stored_channel == LauncherConfig.CHANNEL_DEV:
		state.channel = LauncherConfig.CHANNEL_DEV
	state.close_on_launch = LauncherJson.get_bool(dict, "close_on_launch", true)
	var current_dict: Dictionary = LauncherJson.get_dict(dict, "current")
	if not current_dict.is_empty():
		state.current = InstalledVersion.from_dict(current_dict)
	var previous_dict: Dictionary = LauncherJson.get_dict(dict, "previous")
	if not previous_dict.is_empty():
		state.previous = InstalledVersion.from_dict(previous_dict)
	if state.current == null:
		state.current = state.previous
		state.previous = null
	if state.previous != null and state.previous.tag == state.current.tag:
		state.previous = null
	return state


func can_prune() -> bool:
	return trusted and current != null


func to_dict() -> Dictionary:
	return {
		"schema_version": SCHEMA_VERSION,
		"channel": channel,
		"close_on_launch": close_on_launch,
		"current": current.to_dict() if current != null else null,
		"previous": previous.to_dict() if previous != null else null,
	}


## Atomic write: state.json.tmp is written and re-read, the previous valid state.json is kept
## as state.json.bak, then the temp file replaces state.json.
func save_to(path: String) -> Error:
	var tmp_path: String = path + ".tmp"
	var file: FileAccess = FileAccess.open(tmp_path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	var stored: bool = file.store_string(JSON.stringify(to_dict(), "\t", false) + "\n")
	file.close()
	if not stored or _parse_file(tmp_path) == null:
		return ERR_FILE_CANT_WRITE
	if _parse_file(path) != null and DirAccess.copy_absolute(path, backup_path(path)) != OK:
		push_warning("Could not back up launcher state: %s" % path)
	return DirAccess.rename_absolute(tmp_path, path)


## Makes `entry` the current version, keeps the old current as previous.
## Returns tags whose directories are no longer referenced and may be deleted.
func record_install(entry: InstalledVersion) -> PackedStringArray:
	var removed: PackedStringArray = PackedStringArray()
	if current != null and current.tag != entry.tag:
		if previous != null and previous.tag != entry.tag and previous.tag != current.tag:
			var _added: bool = removed.append(previous.tag)
		previous = current
	elif previous != null and previous.tag == entry.tag:
		previous = null
	current = entry
	trusted = true
	return removed


func can_rollback() -> bool:
	return previous != null and current != null and previous.tag != current.tag


## Swaps current and previous. Returns false when there is nothing to roll back to.
func rollback() -> bool:
	if not can_rollback():
		return false
	var newer: InstalledVersion = current
	current = previous
	previous = newer
	trusted = true
	return true


func referenced_tags() -> PackedStringArray:
	var tags: PackedStringArray = PackedStringArray()
	if current != null:
		var _added_current: bool = tags.append(current.tag)
	if previous != null:
		var _added_previous: bool = tags.append(previous.tag)
	return tags
