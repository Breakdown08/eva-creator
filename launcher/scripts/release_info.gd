class_name ReleaseInfo
extends RefCounted
## One GitHub release as returned by the Releases API.

var tag: String = ""
var title: String = ""
var body: String = ""
var prerelease: bool = false
var draft: bool = false
var html_url: String = ""
var published_at: String = ""
## Asset file name -> browser download URL.
var assets: Dictionary[String, String] = { }


static func from_api_dict(data: Dictionary) -> ReleaseInfo:
	var info: ReleaseInfo = ReleaseInfo.new()
	info.tag = LauncherJson.get_str(data, "tag_name")
	info.title = LauncherJson.get_str(data, "name")
	info.body = LauncherJson.get_str(data, "body")
	info.prerelease = LauncherJson.get_bool(data, "prerelease")
	info.draft = LauncherJson.get_bool(data, "draft")
	info.html_url = LauncherJson.get_str(data, "html_url")
	info.published_at = LauncherJson.get_str(data, "published_at")
	for item: Variant in LauncherJson.get_array(data, "assets"):
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var asset: Dictionary = item
		var asset_name: String = LauncherJson.get_str(asset, "name")
		var url: String = LauncherJson.get_str(asset, "browser_download_url")
		if not asset_name.is_empty() and not url.is_empty():
			info.assets[asset_name] = url
	return info


func has_asset(asset_name: String) -> bool:
	return assets.has(asset_name)


func asset_url(asset_name: String) -> String:
	return assets.get(asset_name, "")
