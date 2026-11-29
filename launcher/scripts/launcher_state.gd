class_name LauncherState
extends RefCounted
## Persistent launcher state (user://state.json): channel, settings, current and previous install.

const SCHEMA_VERSION: int = 1

var channel: String = LauncherConfig.CHANNEL_STABLE
var close_on_launch: bool = true
## Keep the Linux application-menu entry (LauncherShortcut) installed.
var desktop_shortcut: bool = true
var current: InstalledVersion = null
var previous: InstalledVersion = null
## True only when the state was read completely from a valid primary state.json. A state from
## state.json.bak, a partly invalid file or a recovery is never trusted: the launcher deletes a
## version directory only when a trusted state drops it during an install (see can_prune()).
var trusted: bool = false
## state.json existed but could not be used as is (unreadable, empty or with invalid entries).
var load_failed: bool = false
## Set by _parse_file() when an entry was dropped or promoted.
var partial: bool = false
## Versions installed in this session (record_install()).
var _session_tags: PackedStringArray = PackedStringArray()
## Session installs covered by a later successful save_to(): the state on disk is then the
## launcher's own verified write, so these tags are trusted even if the session started untrusted
## (first run, recovery). Versions found on disk or read from an untrusted state never are.
var _saved_tags: PackedStringArray = PackedStringArray()


static func backup_path(path: String) -> String:
	return path + ".bak"


## Loads state.json, falling back to state.json.bak for settings. Only a complete, valid primary
## file is trusted; anything else must be reconciled with the disk (LauncherInstaller.recover_state).
static func load_from(path: String) -> LauncherState:
	var primary: LauncherState = _parse_file(path)
	if primary != null and not primary.partial:
		primary.trusted = true
		return primary
	var exists: bool = FileAccess.file_exists(path)
	if exists:
		push_warning("Launcher state is corrupted: %s" % path)
	var state: LauncherState = primary
	if state == null:
		state = _parse_file(backup_path(path))
	if state == null:
		state = LauncherState.new()
	state.trusted = false
	state.load_failed = exists
	return state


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
	state.desktop_shortcut = LauncherJson.get_bool(dict, "desktop_shortcut", true)
	var current_dict: Dictionary = LauncherJson.get_dict(dict, "current")
	if not current_dict.is_empty():
		state.current = InstalledVersion.from_dict(current_dict)
		state.partial = state.partial or state.current == null
	var previous_dict: Dictionary = LauncherJson.get_dict(dict, "previous")
	if not previous_dict.is_empty():
		state.previous = InstalledVersion.from_dict(previous_dict)
		state.partial = state.partial or state.previous == null
	if state.current == null and state.previous != null:
		state.current = state.previous
		state.previous = null
		state.partial = true
	if state.previous != null and state.previous.tag == state.current.tag:
		state.previous = null
		state.partial = true
	return state


## True when the directory of `tag`, dropped by an install, may be deleted: the whole state is
## trusted, or this session installed `tag` itself and saved the state afterwards.
func can_prune(tag: String) -> bool:
	return trusted or _saved_tags.has(tag)


func to_dict() -> Dictionary:
	return {
		"schema_version": SCHEMA_VERSION,
		"channel": channel,
		"close_on_launch": close_on_launch,
		"desktop_shortcut": desktop_shortcut,
		"current": current.to_dict() if current != null else null,
		"previous": previous.to_dict() if previous != null else null,
	}


## Atomic write: state.json.tmp is written and re-read, replaces state.json, and the new verified
## file is then copied to state.json.bak (the backup never lags behind the primary file).
func save_to(path: String) -> Error:
	var tmp_path: String = path + ".tmp"
	var file: FileAccess = FileAccess.open(tmp_path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	var stored: bool = file.store_string(JSON.stringify(to_dict(), "\t", false) + "\n")
	file.close()
	if not stored or _parse_file(tmp_path) == null:
		return ERR_FILE_CANT_WRITE
	var err: Error = DirAccess.rename_absolute(tmp_path, path)
	if err != OK:
		return err
	_saved_tags = _session_tags.duplicate()
	if DirAccess.copy_absolute(path, backup_path(path)) != OK:
		push_warning("Could not back up launcher state: %s" % path)
	return OK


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
	if not _session_tags.has(entry.tag):
		var _recorded: bool = _session_tags.append(entry.tag)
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
	return true


func referenced_tags() -> PackedStringArray:
	var tags: PackedStringArray = PackedStringArray()
	if current != null:
		var _added_current: bool = tags.append(current.tag)
	if previous != null:
		var _added_previous: bool = tags.append(previous.tag)
	return tags
