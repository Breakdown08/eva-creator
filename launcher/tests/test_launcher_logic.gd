extends SceneTree
## Network-free launcher logic suite.
## Source mode:  godot --headless --path launcher --script res://tests/test_launcher_logic.gd
## Export mode:  godot --headless --main-pack <launcher.pck> --script <abs>/test_launcher_logic.gd \
##                 -- --fixtures=<abs>/tests/fixtures

const UNREACHABLE_URL: String = "https://127.0.0.1:1/asset"

var _passed: int = 0
var _failures: Array[String] = []
var _fixtures: String = "res://tests/fixtures"
var _tmp: String = ""
var _installer_suite_finished: bool = false


func _initialize() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--fixtures="):
			_fixtures = arg.trim_prefix("--fixtures=")
	_tmp = "user://launcher_logic_test_%d" % Time.get_ticks_usec()
	_run()


func _run() -> void:
	_expect(LauncherFs.ensure_dir(_tmp), "temp dir created")
	_test_parse_releases()
	_test_select_latest()
	_test_compare_versions()
	_test_godot_versions()
	_test_release_meta()
	_test_install_kind()
	_test_launcher_update_notice()
	_test_sha256sums()
	_test_state_and_rollback()
	_test_state_persistence()
	_test_stale_dirs()
	_test_http_errors()
	_test_launch_command()
	_test_safe_paths()
	_test_zip_extraction()
	_test_tar_extraction()
	await _test_installer_offline()
	_expect(_installer_suite_finished, "installer: async suite ran to completion")
	_expect(LauncherFs.remove_recursive(_tmp), "temp dir removed")

	if _failures.is_empty():
		print("LAUNCHER LOGIC SUITE PASSED: %d checks OK, 0 failures." % _passed)
		quit(0)
	else:
		printerr("LAUNCHER LOGIC SUITE FAILED: %d passed, %d failed:" % [_passed, _failures.size()])
		for msg: String in _failures:
			printerr("  - %s" % msg)
		quit(1)


func _expect(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
	else:
		_failures.append(label)


func _fixture_text(file_name: String) -> String:
	return FileAccess.get_file_as_string(_fixtures.path_join(file_name))


func _fixture_releases() -> Array[ReleaseInfo]:
	return LauncherLogic.parse_releases(_fixture_text("releases.json")).releases


func _meta(file_name: String) -> ReleaseMeta:
	return ReleaseMeta.parse(_fixture_text(file_name))


func _test_parse_releases() -> void:
	var list: ReleaseList = LauncherLogic.parse_releases(_fixture_text("releases.json"))
	_expect(list.error.is_empty(), "releases: fixture parses without error")
	_expect(
		list.releases.size() == 5,
		"releases: 5 tagged releases (got %d)" % list.releases.size(),
	)
	var v020: ReleaseInfo = LauncherLogic.find_release(list.releases, "v0.2.0")
	_expect(v020 != null, "releases: v0.2.0 found")
	if v020 != null:
		_expect(v020.assets.size() == 5, "releases: asset without URL skipped")
		_expect(v020.body == "Лаунчер и быстрые обновления", "releases: Cyrillic body kept")
		_expect(
			v020.asset_url("eva-creator-v0.2.0.pck")
			== "https://example.invalid/v020/eva-creator-v0.2.0.pck",
			"releases: asset URL mapped",
		)
	var draft: ReleaseInfo = LauncherLogic.find_release(list.releases, "v0.2.1")
	_expect(
		draft != null and draft.draft and draft.published_at.is_empty(),
		"releases: draft with null date",
	)
	_expect(
		not LauncherLogic.parse_releases("{not json").error.is_empty(),
		"releases: broken JSON -> error",
	)
	_expect(
		not LauncherLogic.parse_releases("{\"message\": \"Not Found\"}").error.is_empty(),
		"releases: API error object -> error",
	)
	var bom: String = String.chr(LauncherLogic.BOM_CODE) + "[]"
	var ok_response: HttpResponse = HttpResponse.make(
		HTTPRequest.RESULT_SUCCESS,
		200,
		bom.to_utf8_buffer(),
	)
	_expect(
		LauncherLogic.releases_from_response(ok_response, 0.0).error.is_empty(),
		"releases: BOM body accepted",
	)


func _test_select_latest() -> void:
	var releases: Array[ReleaseInfo] = _fixture_releases()
	var stable: ReleaseInfo = LauncherLogic.select_latest(releases, LauncherConfig.CHANNEL_STABLE)
	_expect(
		stable != null and stable.tag == "v0.2.0",
		"select: stable -> v0.2.0 (draft and meta-less skipped)",
	)
	var dev: ReleaseInfo = LauncherLogic.select_latest(releases, LauncherConfig.CHANNEL_DEV)
	_expect(dev != null and dev.tag == "v0.3.0-dev.2", "select: dev -> v0.3.0-dev.2")
	var empty: Array[ReleaseInfo] = []
	_expect(
		LauncherLogic.select_latest(empty, LauncherConfig.CHANNEL_DEV) == null,
		"select: empty -> null",
	)
	var only_dev: Array[ReleaseInfo] = []
	for info: ReleaseInfo in releases:
		if info.prerelease:
			only_dev.append(info)
	_expect(
		LauncherLogic.select_latest(only_dev, LauncherConfig.CHANNEL_STABLE) == null,
		"select: stable ignores dev",
	)
	var newer_stable: ReleaseInfo = ReleaseInfo.new()
	newer_stable.tag = "v0.3.0"
	newer_stable.assets = { LauncherConfig.META_ASSET: "a", LauncherConfig.SUMS_ASSET: "b" }
	var mixed: Array[ReleaseInfo] = releases.duplicate()
	mixed.append(newer_stable)
	var dev_pick: ReleaseInfo = LauncherLogic.select_latest(mixed, LauncherConfig.CHANNEL_DEV)
	_expect(
		dev_pick != null and dev_pick.tag == "v0.3.0",
		"select: dev picks stable newer than prerelease",
	)


func _test_compare_versions() -> void:
	_expect(LauncherLogic.compare_versions("v0.2.0", "0.1.1") == 1, "semver: 0.2.0 > 0.1.1")
	_expect(LauncherLogic.compare_versions("0.1.10", "0.1.9") == 1, "semver: numeric not lexical")
	_expect(LauncherLogic.compare_versions("v1.0.0", "1.0.0") == 0, "semver: v prefix ignored")
	_expect(
		LauncherLogic.compare_versions("0.3.0-dev.2", "0.3.0") == -1,
		"semver: prerelease < release",
	)
	_expect(
		LauncherLogic.compare_versions("0.3.0-dev.10", "0.3.0-dev.9") == 1,
		"semver: natural suffix",
	)
	_expect(
		LauncherLogic.compare_versions("1.0", "1.0.0+build5") == 0,
		"semver: padding and build metadata",
	)
	_expect(LauncherLogic.compare_versions("", "0.0.1") == -1, "semver: empty is lowest")


func _test_godot_versions() -> void:
	_expect(
		LauncherLogic.normalize_godot_version("4.7.2.stable.official.abc") == "4.7.2",
		"godot: long string",
	)
	_expect(LauncherLogic.normalize_godot_version("4.7") == "4.7.0", "godot: missing patch")
	var info: Dictionary = Engine.get_version_info()
	var engine_string: String = LauncherJson.get_str(info, "string")
	_expect(
		LauncherLogic.engine_version() == LauncherLogic.normalize_godot_version(engine_string),
		"godot: engine_version matches %s" % engine_string,
	)
	_expect(LauncherLogic.engine_version().count(".") == 2, "godot: engine_version is X.Y.Z")


func _test_release_meta() -> void:
	var meta: ReleaseMeta = _meta("release_meta_v0.2.0.json")
	_expect(meta.error.is_empty(), "meta: v0.2.0 valid")
	_expect(meta.version == "0.2.0" and meta.tag == "v0.2.0", "meta: version and tag")
	_expect(meta.schema_version == 1 and meta.godot_version == "4.7.2", "meta: schema and engine")
	_expect(
		meta.platform_asset("linux") == "eva-creator-v0.2.0-linux-x86_64.tar.gz",
		"meta: linux asset",
	)
	_expect(
		meta.platform_asset("windows") == "eva-creator-v0.2.0-windows-x86_64.zip",
		"meta: windows asset",
	)
	_expect(meta.platform_asset("macos").is_empty(), "meta: unknown platform")
	_expect(
		meta.launcher_asset("linux") == "eva-creator-launcher-linux-x86_64.tar.gz",
		"meta: launcher asset",
	)
	var legacy: ReleaseMeta = _meta("release_meta_v0.1.1.json")
	_expect(
		legacy.error.is_empty() and legacy.launcher_version.is_empty(),
		"meta: v0.1.1 without launcher fields",
	)
	_expect(
		not _meta("release_meta_future_schema.json").error.is_empty(),
		"meta: future schema rejected",
	)
	_expect(not ReleaseMeta.parse("[1,2]").error.is_empty(), "meta: non-object rejected")
	_expect(
		not ReleaseMeta.parse("{\"version\": \"1\"}").error.is_empty(),
		"meta: missing fields rejected",
	)


func _test_install_kind() -> void:
	var same: ReleaseMeta = _meta("release_meta_v0.2.0.json")
	var newer: ReleaseMeta = _meta("release_meta_new_engine.json")
	_expect(
		LauncherLogic.choose_install_kind(same, "4.7.2") == LauncherConfig.KIND_PCK,
		"kind: same engine -> pck",
	)
	_expect(
		LauncherLogic.choose_install_kind(same, "4.7.2.stable") == LauncherConfig.KIND_PCK,
		"kind: engine string normalized",
	)
	_expect(
		LauncherLogic.choose_install_kind(newer, "4.7.2") == LauncherConfig.KIND_FULL,
		"kind: other engine -> full",
	)
	_expect(
		LauncherLogic.choose_install_kind(same, "4.7.1") == LauncherConfig.KIND_FULL,
		"kind: patch differs -> full",
	)
	var no_pck: ReleaseMeta = _meta("release_meta_v0.2.0.json")
	no_pck.pck_asset = ""
	_expect(
		LauncherLogic.choose_install_kind(no_pck, "4.7.2") == LauncherConfig.KIND_FULL,
		"kind: no pck -> full",
	)
	_expect(
		LauncherLogic.install_asset_name(same, LauncherConfig.KIND_PCK, "linux")
		== "eva-creator-v0.2.0.pck",
		"asset: pck",
	)
	_expect(
		LauncherLogic.install_asset_name(newer, LauncherConfig.KIND_FULL, "windows")
		== "eva-creator-v0.4.0-windows-x86_64.zip",
		"asset: windows full",
	)
	_expect(
		LauncherLogic.install_asset_name(newer, LauncherConfig.KIND_FULL, "linux")
		== "eva-creator-v0.4.0-linux-x86_64.tar.gz",
		"asset: linux full",
	)


func _test_launcher_update_notice() -> void:
	_expect(not LauncherLogic.is_launcher_update_available(null), "notice: no meta")
	_expect(
		not LauncherLogic.is_launcher_update_available(_meta("release_meta_v0.1.1.json")),
		"notice: legacy",
	)
	_expect(
		not LauncherLogic.is_launcher_update_available(_meta("release_meta_v0.2.0.json")),
		"notice: same version",
	)
	_expect(
		LauncherLogic.is_launcher_update_available(_meta("release_meta_new_engine.json")),
		"notice: newer launcher",
	)


func _test_sha256sums() -> void:
	var sums: Dictionary[String, String] = LauncherLogic.parse_sha256sums(
		_fixture_text("SHA256SUMS.fixture")
	)
	_expect(sums.size() == 2, "sums: 2 valid lines (got %d)" % sums.size())
	_expect(sums.has("payload.bin"), "sums: BOM + CRLF line parsed")
	_expect(
		_sum(sums, "release-meta.json", "")
		== "1c7fb4f19523840bf4284cd2fffa4ffda17e6c3722d6673398f086c505e447c6",
		"sums: binary-mode '*' entry, lowercased",
	)
	_expect(
		not sums.has("bogus.txt") and not sums.has("bad-hex.bin"),
		"sums: malformed lines skipped",
	)
	var payload: String = _fixtures.path_join("payload.bin")
	_expect(
		LauncherLogic.sha256_file(payload) == _sum(sums, "payload.bin", "-"),
		"sha: file hash matches SHA256SUMS",
	)
	_expect(LauncherLogic.verify_sha256(payload, _sum(sums, "payload.bin", "")), "sha: verify ok")
	_expect(not LauncherLogic.verify_sha256(payload, "abc"), "sha: short digest rejected")
	var meta_bytes: PackedByteArray = FileAccess.get_file_as_bytes(
		_fixtures.path_join("release_meta_v0.2.0.json")
	)
	_expect(
		LauncherLogic.sha256_bytes(meta_bytes) == _sum(sums, "release-meta.json", "-"),
		"sha: bytes hash",
	)
	var tampered: String = _tmp.path_join("payload_tampered.bin")
	var data: PackedByteArray = FileAccess.get_file_as_bytes(payload)
	data[0] = data[0] ^ 1
	_expect(LauncherFs.write_bytes(tampered, data), "sha: tampered copy written")
	_expect(
		not LauncherLogic.verify_sha256(tampered, _sum(sums, "payload.bin", "")),
		"sha: tampered file rejected",
	)
	_expect(LauncherLogic.sha256_file(_tmp.path_join("missing.bin")).is_empty(), "sha: missing file -> empty")
	_expect(
		LauncherLogic.sha256_bytes("abc".to_utf8_buffer())
		== "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
		"sha: known vector",
	)


func _sum(sums: Dictionary[String, String], key: String, fallback: String) -> String:
	var value: String = sums.get(key, fallback)
	return value


func _entry(tag: String) -> InstalledVersion:
	return InstalledVersion.create(
		tag,
		tag.trim_prefix("v"),
		LauncherConfig.KIND_PCK,
		"eva-creator-%s.pck" % tag,
		"4.7.2",
	)


func _test_state_and_rollback() -> void:
	var state: LauncherState = LauncherState.new()
	_expect(not state.can_rollback() and not state.rollback(), "state: nothing to roll back")
	_expect(state.record_install(_entry("v0.1.0")).is_empty(), "state: first install removes nothing")
	_expect(
		state.current.tag == "v0.1.0" and state.previous == null,
		"state: first install current",
	)
	_expect(state.record_install(_entry("v0.1.1")).is_empty(), "state: second install removes nothing")
	_expect(
		state.current.tag == "v0.1.1" and state.previous.tag == "v0.1.0",
		"state: previous kept",
	)
	var removed: PackedStringArray = state.record_install(_entry("v0.2.0"))
	_expect(
		removed == PackedStringArray(["v0.1.0"]),
		"state: oldest version dropped (%s)" % ",".join(removed),
	)
	_expect(state.current.tag == "v0.2.0" and state.previous.tag == "v0.1.1", "state: rotation")
	_expect(state.record_install(_entry("v0.2.0")).is_empty(), "state: reinstall removes nothing")
	_expect(state.previous.tag == "v0.1.1", "state: reinstall keeps previous")
	_expect(state.rollback(), "state: rollback succeeds")
	_expect(
		state.current.tag == "v0.1.1" and state.previous.tag == "v0.2.0",
		"state: rollback swaps",
	)
	_expect(state.record_install(_entry("v0.2.0")).is_empty(), "state: install of previous removes nothing")
	_expect(
		state.current.tag == "v0.2.0" and state.previous.tag == "v0.1.1",
		"state: back to newest",
	)


func _test_state_persistence() -> void:
	var path: String = _tmp.path_join("state.json")
	var fresh: LauncherState = LauncherState.load_from(path)
	_expect(
		fresh.current == null and fresh.channel == LauncherConfig.CHANNEL_STABLE,
		"persist: defaults",
	)
	_expect(fresh.close_on_launch, "persist: close on launch by default")
	var state: LauncherState = LauncherState.new()
	state.channel = LauncherConfig.CHANNEL_DEV
	state.close_on_launch = false
	var _r1: PackedStringArray = state.record_install(_entry("v0.1.1"))
	var full: InstalledVersion = InstalledVersion.create(
		"v0.2.0",
		"0.2.0",
		LauncherConfig.KIND_FULL,
		"eva-creator-v0.2.0-linux-x86_64/eva-creator.x86_64",
		"4.8.0",
	)
	var _r2: PackedStringArray = state.record_install(full)
	_expect(state.save_to(path) == OK, "persist: saved")
	_expect(not FileAccess.file_exists(path + ".tmp"), "persist: temp file renamed")
	var loaded: LauncherState = LauncherState.load_from(path)
	_expect(
		loaded.channel == LauncherConfig.CHANNEL_DEV and not loaded.close_on_launch,
		"persist: settings",
	)
	_expect(
		loaded.current != null and loaded.current.kind == LauncherConfig.KIND_FULL,
		"persist: current kind",
	)
	_expect(loaded.current.launch_file == full.launch_file, "persist: launch file")
	_expect(loaded.previous != null and loaded.previous.tag == "v0.1.1", "persist: previous")

	_expect(
		LauncherFs.write_bytes(path, "{broken".to_utf8_buffer()),
		"persist: corrupt file written",
	)
	_expect(LauncherState.load_from(path).current == null, "persist: corrupt -> defaults")
	var unsafe: String = JSON.stringify(
		{
			"current": { "tag": "../../etc", "kind": "pck", "launch_file": "x.pck" },
			"previous": { "tag": "v0.1.0", "kind": "full", "launch_file": "a/eva-creator.x86_64" },
			"channel": "weird",
		},
	)
	_expect(LauncherFs.write_bytes(path, unsafe.to_utf8_buffer()), "persist: unsafe file written")
	var sanitized: LauncherState = LauncherState.load_from(path)
	_expect(
		sanitized.current != null and sanitized.current.tag == "v0.1.0",
		"persist: unsafe current dropped",
	)
	_expect(sanitized.previous == null, "persist: previous promoted")
	_expect(
		sanitized.channel == LauncherConfig.CHANNEL_STABLE,
		"persist: unknown channel -> stable",
	)


func _test_stale_dirs() -> void:
	var state: LauncherState = LauncherState.new()
	var _r1: PackedStringArray = state.record_install(_entry("v0.2.0"))
	var _r2: PackedStringArray = state.record_install(_entry("v0.3.0"))
	var stale: PackedStringArray = LauncherLogic.stale_version_dirs(
		PackedStringArray(["v0.1.0", "v0.2.0", ".download", ".staging-v0.4.0", "v0.3.0"]),
		state,
	)
	_expect(
		stale == PackedStringArray(["v0.1.0"]),
		"stale: only unreferenced version (%s)" % ",".join(stale),
	)


func _response(result: int, code: int, headers: PackedStringArray) -> HttpResponse:
	var response: HttpResponse = HttpResponse.make(result, code, PackedByteArray())
	response.headers = headers
	return response


func _test_http_errors() -> void:
	var none: PackedStringArray = PackedStringArray()
	var ok: HttpResponse = _response(HTTPRequest.RESULT_SUCCESS, 200, none)
	_expect(LauncherLogic.describe_http_error(ok, 0.0).is_empty(), "http: 200 ok")
	for result: int in [
		HTTPRequest.RESULT_CANT_RESOLVE,
		HTTPRequest.RESULT_CANT_CONNECT,
		HTTPRequest.RESULT_NO_RESPONSE,
	]:
		_expect(
			LauncherLogic.describe_http_error(_response(result, 0, none), 0.0)
			== LauncherLogic.OFFLINE_MESSAGE,
			"http: offline result %d" % result,
		)
	var limited: HttpResponse = _response(
		HTTPRequest.RESULT_SUCCESS,
		403,
		PackedStringArray(["X-RateLimit-Remaining: 0", "X-RateLimit-Reset: 1600"]),
	)
	var limit_msg: String = LauncherLogic.describe_http_error(limited, 1000.0)
	_expect(
		limit_msg.contains("ограничил") and limit_msg.contains("10 мин"),
		"http: rate limit with reset (%s)" % limit_msg,
	)
	var forbidden: String = LauncherLogic.describe_http_error(
		_response(HTTPRequest.RESULT_SUCCESS, 403, none),
		0.0,
	)
	_expect(forbidden.contains("403") and not forbidden.contains("ограничил"), "http: plain 403")
	_expect(LauncherLogic.describe_http_error(_response(HTTPRequest.RESULT_SUCCESS, 429, none), 0.0).contains(
			"ограничил"
		), "http: 429")
	_expect(LauncherLogic.describe_http_error(_response(HTTPRequest.RESULT_SUCCESS, 404, none), 0.0).contains(
			"404"
		), "http: 404")
	_expect(LauncherLogic.describe_http_error(_response(HTTPRequest.RESULT_SUCCESS, 503, none), 0.0).contains(
			"503"
		), "http: 503")
	_expect(not LauncherLogic.describe_http_error(_response(HTTPRequest.RESULT_TIMEOUT, 0, none), 0.0).is_empty(), "http: timeout")
	_expect(not LauncherLogic.describe_http_error(_response(
			HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR,
			0,
			none,
		), 0.0).is_empty(), "http: tls")
	var offline_list: ReleaseList = LauncherLogic.releases_from_response(
		_response(HTTPRequest.RESULT_CANT_CONNECT, 0, none),
		0.0,
	)
	_expect(
		offline_list.error == LauncherLogic.OFFLINE_MESSAGE and offline_list.releases.is_empty(),
		"http: offline list",
	)


func _test_launch_command() -> void:
	_expect(
		LauncherLogic.runner_binary_name("/opt/l/eva-creator-launcher.x86_64")
		== "eva-creator.x86_64",
		"runner: linux",
	)
	_expect(
		LauncherLogic.runner_binary_name("C:/l/eva-creator-launcher.exe") == "eva-creator.exe",
		"runner: windows",
	)
	_expect(
		LauncherLogic.runner_binary_name("/usr/bin/godot") == "eva-creator",
		"runner: no extension",
	)
	_expect(
		LauncherLogic.runner_pck_path("/v/eva-creator.x86_64") == "/v/eva-creator.pck",
		"runner: pck next to binary",
	)
	_expect(
		LauncherLogic.runner_pck_path("/v/eva-creator") == "/v/eva-creator.pck",
		"runner: pck without extension",
	)

	var dir: String = ProjectSettings.globalize_path(_tmp.path_join("versions/v0.2.0"))
	var pck: InstalledVersion = InstalledVersion.create(
		"v0.2.0",
		"0.2.0",
		LauncherConfig.KIND_PCK,
		"eva-creator.x86_64",
		"4.7.2",
	)
	_expect(
		not LauncherLogic.build_launch_command(null, dir).error.is_empty(),
		"launch: none installed",
	)
	_expect(
		not LauncherLogic.build_launch_command(pck, dir).error.is_empty(),
		"launch: missing runner reported",
	)
	_expect(
		LauncherFs.write_bytes(dir.path_join("eva-creator.x86_64"), PackedByteArray([1])),
		"launch: runner file",
	)
	_expect(
		not LauncherLogic.build_launch_command(pck, dir).error.is_empty(),
		"launch: missing pck reported",
	)
	_expect(
		LauncherFs.write_bytes(dir.path_join("eva-creator.pck"), PackedByteArray([1])),
		"launch: pck file",
	)
	var command: LaunchCommand = LauncherLogic.build_launch_command(pck, dir)
	_expect(command.error.is_empty(), "launch: pck ok (%s)" % command.error)
	_expect(
		command.path == dir.path_join("eva-creator.x86_64") and command.args.is_empty(),
		"launch: runs runner binary",
	)

	var full: InstalledVersion = InstalledVersion.create(
		"v0.2.0",
		"0.2.0",
		LauncherConfig.KIND_FULL,
		"bin/eva-creator.x86_64",
		"4.8.0",
	)
	_expect(
		not LauncherLogic.build_launch_command(full, dir).error.is_empty(),
		"launch: missing binary reported",
	)
	_expect(
		LauncherFs.write_bytes(dir.path_join("bin/eva-creator.x86_64"), PackedByteArray([1])),
		"launch: bin file",
	)
	var full_cmd: LaunchCommand = LauncherLogic.build_launch_command(full, dir)
	_expect(
		full_cmd.error.is_empty() and full_cmd.path == dir.path_join("bin/eva-creator.x86_64"),
		"launch: full binary",
	)
	_expect(full_cmd.args.is_empty(), "launch: full binary without args")
	var weird: InstalledVersion = InstalledVersion.create(
		"v0.2.0",
		"0.2.0",
		"zip",
		"bin/eva-creator.x86_64",
		"4.8.0",
	)
	_expect(
		not LauncherLogic.build_launch_command(weird, dir).error.is_empty(),
		"launch: unknown kind",
	)


func _test_safe_paths() -> void:
	_expect(LauncherLogic.is_safe_relative_path("a/b.pck"), "path: nested ok")
	_expect(LauncherLogic.is_safe_relative_path("v0.2.0-dev.1"), "path: tag ok")
	for bad: String in ["", "/etc/passwd", "../x", "a/../../b", "C:/x", "a\\b"]:
		_expect(not LauncherLogic.is_safe_relative_path(bad), "path: rejects '%s'" % bad)


func _write_zip(path: String, files: Dictionary[String, String]) -> bool:
	var packer: ZIPPacker = ZIPPacker.new()
	if packer.open(path) != OK:
		return false
	for entry: String in files:
		if packer.start_file(entry) != OK:
			return false
		if packer.write_file(files[entry].to_utf8_buffer()) != OK:
			return false
		if packer.close_file() != OK:
			return false
	return packer.close() == OK


func _test_zip_extraction() -> void:
	var archive: String = _tmp.path_join("full.zip")
	var root: String = "eva-creator-v9.0.0-windows-x86_64"
	var files: Dictionary[String, String] = {
		root + "/eva-creator.exe": "exe",
		root + "/eva-creator.pck": "pck",
		root + "/README.md": "readme",
	}
	_expect(_write_zip(archive, files), "zip: fixture archive written")
	var dest: String = _tmp.path_join("zip_out")
	_expect(LauncherFs.extract_archive(archive, dest).is_empty(), "zip: extracted")
	_expect(
		FileAccess.get_file_as_string(dest.path_join(root + "/README.md")) == "readme",
		"zip: content",
	)
	_expect(
		LauncherFs.find_binary(dest, "windows") == root + "/eva-creator.exe",
		"zip: binary found",
	)
	_expect(LauncherFs.find_binary(dest, "linux").is_empty(), "zip: no linux binary")
	var evil: String = _tmp.path_join("evil.zip")
	var evil_files: Dictionary[String, String] = { "../escaped.txt": "x" }
	_expect(_write_zip(evil, evil_files), "zip: evil archive written")
	_expect(
		not LauncherFs.extract_archive(evil, _tmp.path_join("evil_out")).is_empty(),
		"zip: traversal rejected",
	)
	_expect(not FileAccess.file_exists(_tmp.path_join("escaped.txt")), "zip: nothing escaped")
	_expect(not LauncherFs.extract_archive(_tmp.path_join("x.rar"), dest).is_empty(), "zip: unknown format")


func _test_tar_extraction() -> void:
	if OS.get_name() != "Linux":
		return
	var src: String = ProjectSettings.globalize_path(_tmp.path_join("tar_src"))
	var root: String = "eva-creator-v9.0.0-linux-x86_64"
	_expect(
		LauncherFs.write_bytes(src.path_join(root + "/eva-creator.x86_64"), "bin".to_utf8_buffer()),
		"tar: src",
	)
	_expect(
		FileAccess.set_unix_permissions(src.path_join(root + "/eva-creator.x86_64"), 493) == OK,
		"tar: src exec bit",
	)
	var archive: String = ProjectSettings.globalize_path(_tmp.path_join("full.tar.gz"))
	var output: Array = []
	var code: int = OS.execute(
		"tar",
		PackedStringArray(["-czf", archive, "-C", src, root]),
		output,
		true,
	)
	_expect(code == 0, "tar: fixture archive created")
	var dest: String = _tmp.path_join("tar_out")
	_expect(LauncherFs.extract_archive(archive, dest).is_empty(), "tar: extracted")
	var binary: String = LauncherFs.find_binary(dest, "linux")
	_expect(binary == root + "/eva-creator.x86_64", "tar: binary found (%s)" % binary)
	var perms: int = FileAccess.get_unix_permissions(
		ProjectSettings.globalize_path(dest.path_join(binary))
	)
	_expect((perms & FileAccess.UNIX_EXECUTE_OWNER) != 0, "tar: exec bit preserved")
	_expect(
		not LauncherFs.extract_archive(_tmp.path_join("missing.tar.gz"), dest).is_empty(),
		"tar: missing archive",
	)


func _test_installer_offline() -> void:
	var installer: LauncherInstaller = LauncherInstaller.new()
	installer.base_dir = _tmp.path_join("installer")
	root.add_child(installer)
	await process_frame
	var release: ReleaseInfo = ReleaseInfo.new()
	release.tag = "v0.2.0"
	release.assets = {
		LauncherConfig.META_ASSET: UNREACHABLE_URL,
		LauncherConfig.SUMS_ASSET: UNREACHABLE_URL,
	}
	var state: LauncherState = LauncherState.new()
	var outcome: InstallOutcome = await installer.install(release, state)
	_expect(
		not outcome.ok and outcome.error == LauncherLogic.OFFLINE_MESSAGE,
		"installer: offline (%s)" % outcome.error,
	)
	_expect(state.current == null, "installer: state untouched")
	_expect(
		not DirAccess.dir_exists_absolute(installer.version_dir("v0.2.0")),
		"installer: no version dir",
	)
	var no_assets: ReleaseInfo = ReleaseInfo.new()
	no_assets.tag = "v0.2.0"
	var missing: InstallOutcome = await installer.install(no_assets, state)
	_expect(not missing.ok and not missing.error.is_empty(), "installer: release without meta")
	var unsafe: ReleaseInfo = ReleaseInfo.new()
	unsafe.tag = "../escape"
	var unsafe_outcome: InstallOutcome = await installer.install(unsafe, state)
	_expect(not unsafe_outcome.ok, "installer: unsafe tag rejected")
	installer.queue_free()
	_installer_suite_finished = true
