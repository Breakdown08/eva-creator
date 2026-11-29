class_name InstalledVersion
extends RefCounted
## One installed editor version stored under user://versions/<tag>/.

var tag: String = ""
var version: String = ""
## LauncherConfig.KIND_PCK or LauncherConfig.KIND_FULL.
var kind: String = ""
## File to launch, relative to the version directory.
var launch_file: String = ""
var godot_version: String = ""


static func create(
	p_tag: String,
	p_version: String,
	p_kind: String,
	p_launch_file: String,
	p_godot_version: String,
) -> InstalledVersion:
	var entry: InstalledVersion = InstalledVersion.new()
	entry.tag = p_tag
	entry.version = p_version
	entry.kind = p_kind
	entry.launch_file = p_launch_file
	entry.godot_version = p_godot_version
	return entry


static func from_dict(data: Dictionary) -> InstalledVersion:
	var entry: InstalledVersion = InstalledVersion.create(
		LauncherJson.get_str(data, "tag"),
		LauncherJson.get_str(data, "version"),
		LauncherJson.get_str(data, "kind"),
		LauncherJson.get_str(data, "launch_file"),
		LauncherJson.get_str(data, "godot_version"),
	)
	var valid_kind: bool = (
		entry.kind == LauncherConfig.KIND_PCK or entry.kind == LauncherConfig.KIND_FULL
	)
	if entry.tag.is_empty() or entry.launch_file.is_empty() or not valid_kind:
		return null
	if not LauncherLogic.is_safe_relative_path(entry.tag):
		return null
	if not LauncherLogic.is_safe_relative_path(entry.launch_file):
		return null
	return entry


func to_dict() -> Dictionary:
	return {
		"tag": tag,
		"version": version,
		"kind": kind,
		"launch_file": launch_file,
		"godot_version": godot_version,
	}


func display_name() -> String:
	return tag if not tag.is_empty() else version
