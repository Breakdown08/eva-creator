class_name ReleaseMeta
extends RefCounted
## Parsed release-meta.json published with every release.

var version: String = ""
var tag: String = ""
var channel: String = ""
var godot_version: String = ""
var schema_version: int = 0
var pck_asset: String = ""
var linux_asset: String = ""
var windows_asset: String = ""
var launcher_version: String = ""
var launcher_linux_asset: String = ""
var launcher_windows_asset: String = ""
## Empty when the file is valid.
var error: String = ""


static func parse(text: String) -> ReleaseMeta:
	var meta: ReleaseMeta = ReleaseMeta.new()
	var data: Variant = LauncherJson.parse(text)
	if typeof(data) != TYPE_DICTIONARY:
		meta.error = "Файл release-meta.json повреждён."
		return meta
	var dict: Dictionary = data
	meta.version = LauncherJson.get_str(dict, "version")
	meta.tag = LauncherJson.get_str(dict, "tag")
	meta.channel = LauncherJson.get_str(dict, "channel")
	meta.godot_version = LauncherJson.get_str(dict, "godot_version")
	meta.schema_version = LauncherJson.get_int(dict, "schema_version")
	meta.pck_asset = LauncherJson.get_str(dict, "pck_asset")
	meta.linux_asset = LauncherJson.get_str(dict, "linux_asset")
	meta.windows_asset = LauncherJson.get_str(dict, "windows_asset")
	meta.launcher_version = LauncherJson.get_str(dict, "launcher_version")
	meta.launcher_linux_asset = LauncherJson.get_str(dict, "launcher_linux_asset")
	meta.launcher_windows_asset = LauncherJson.get_str(dict, "launcher_windows_asset")
	if meta.version.is_empty() or meta.tag.is_empty() or meta.godot_version.is_empty():
		meta.error = "В release-meta.json не хватает обязательных полей."
	elif meta.schema_version < 1:
		meta.error = "В release-meta.json неверная версия схемы."
	elif meta.schema_version > LauncherConfig.SUPPORTED_SCHEMA_VERSION:
		meta.error = "Этот релиз требует более новый лаунчер. Скачайте его со страницы релизов."
	return meta


func platform_asset(platform: String) -> String:
	if platform == LauncherConfig.PLATFORM_LINUX:
		return linux_asset
	if platform == LauncherConfig.PLATFORM_WINDOWS:
		return windows_asset
	return ""


func launcher_asset(platform: String) -> String:
	if platform == LauncherConfig.PLATFORM_LINUX:
		return launcher_linux_asset
	if platform == LauncherConfig.PLATFORM_WINDOWS:
		return launcher_windows_asset
	return ""
