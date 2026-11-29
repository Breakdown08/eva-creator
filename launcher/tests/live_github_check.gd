extends SceneTree
## Manual read-only check against the live GitHub API (not part of the offline suites).
##   godot --headless --path launcher --script res://tests/live_github_check.gd -- \
##     [--tag=v0.1.1] [--runner=<exported launcher binary>] [--force-full] [--api=<releases JSON URL>]
## `--api` points at a local mirror (see tests/verify_release_assets.sh) to check unpublished assets.
## Installs the release into a temporary user:// directory, verifies SHA256, optionally boots it.

var _passed: int = 0
var _failures: Array[String] = []
var _tag: String = "v0.1.1"
var _runner: String = ""
var _force_full: bool = false
var _api_url: String = LauncherConfig.RELEASES_API_URL


func _initialize() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--tag="):
			_tag = arg.trim_prefix("--tag=")
		elif arg.begins_with("--runner="):
			_runner = arg.trim_prefix("--runner=")
		elif arg.begins_with("--api="):
			_api_url = arg.trim_prefix("--api=")
		elif arg == "--force-full":
			_force_full = true
	_run()


func _expect(cond: bool, label: String) -> void:
	print(("  ok    " if cond else "  FAIL  ") + label)
	if cond:
		_passed += 1
	else:
		_failures.append(label)


func _run() -> void:
	var base: String = "user://live_check_%d" % Time.get_ticks_usec()
	var installer: LauncherInstaller = LauncherInstaller.new()
	installer.base_dir = base
	if not _runner.is_empty():
		installer.runner_source = _runner
	if _force_full:
		installer.engine_version = "0.0.0"
	root.add_child(installer)
	await process_frame

	var response: HttpResponse = await installer.http().get_url(_api_url, LauncherConfig.ACCEPT_API)
	print(
		"API: result=%d code=%d remaining=%s"
		% [response.result, response.code, response.header_value("x-ratelimit-remaining")]
	)
	var list: ReleaseList = LauncherLogic.releases_from_response(
		response,
		Time.get_unix_time_from_system(),
	)
	_expect(list.error.is_empty(), "releases fetched (%s)" % list.error)
	var tags: PackedStringArray = PackedStringArray()
	for info: ReleaseInfo in list.releases:
		var _added: bool = tags.append(info.tag + (" [pre]" if info.prerelease else ""))
	print("releases: %s" % ", ".join(tags))
	var stable: ReleaseInfo = LauncherLogic.select_latest(
		list.releases,
		LauncherConfig.CHANNEL_STABLE,
	)
	_expect(stable != null, "stable latest: %s" % (stable.tag if stable != null else "none"))
	var release: ReleaseInfo = null
	for info: ReleaseInfo in list.releases:
		if info.tag == _tag:
			release = info
	_expect(release != null, "release %s found" % _tag)
	if release == null:
		_finish(installer, base)
		return

	var meta_resp: HttpResponse = await installer.http().get_url(
		release.asset_url(LauncherConfig.META_ASSET),
		LauncherConfig.ACCEPT_BINARY,
	)
	var sums_resp: HttpResponse = await installer.http().get_url(
		release.asset_url(LauncherConfig.SUMS_ASSET),
		LauncherConfig.ACCEPT_BINARY,
	)
	_expect(
		meta_resp.code == 200 and sums_resp.code == 200,
		"release-meta.json and SHA256SUMS downloaded",
	)
	var meta: ReleaseMeta = ReleaseMeta.parse(meta_resp.body.get_string_from_utf8())
	_expect(
		meta.error.is_empty() and meta.tag == _tag,
		"release-meta.json parsed: %s godot=%s" % [meta.tag, meta.godot_version],
	)
	var sums: Dictionary[String, String] = LauncherLogic.parse_sha256sums(
		sums_resp.body.get_string_from_utf8()
	)
	print("SHA256SUMS entries: %s" % ", ".join(PackedStringArray(sums.keys())))
	_expect(sums.has(meta.pck_asset), "SHA256SUMS lists %s" % meta.pck_asset)
	var meta_sum: String = sums.get(LauncherConfig.META_ASSET, "")
	_expect(
		LauncherLogic.sha256_bytes(meta_resp.body) == meta_sum,
		"release-meta.json SHA256 matches",
	)
	var kind: String = LauncherLogic.choose_install_kind(meta, installer.engine_version)
	print("engine=%s -> install kind: %s" % [installer.engine_version, kind])

	var state: LauncherState = LauncherState.new()
	var outcome: InstallOutcome = await installer.install(release, state)
	_expect(
		outcome.ok,
		"installer.install(%s): %s" % [_tag, outcome.error if not outcome.ok else "ok"],
	)
	if outcome.ok:
		var dir: String = installer.version_dir(_tag)
		var launch_target: String = dir.path_join(outcome.entry.launch_file)
		_expect(
			FileAccess.file_exists(launch_target),
			"launch file present: %s" % outcome.entry.launch_file,
		)
		if kind == LauncherConfig.KIND_PCK:
			var pck: String = LauncherLogic.runner_pck_path(launch_target)
			var expected: String = sums.get(meta.pck_asset, "")
			_expect(
				LauncherLogic.verify_sha256(pck, expected),
				"installed pck SHA256 = %s" % expected,
			)
		var saved: LauncherState = LauncherState.load_from(installer.state_path())
		_expect(saved.current != null and saved.current.tag == _tag, "state.json records %s" % _tag)
		var command: LaunchCommand = LauncherLogic.build_launch_command(
			saved.current,
			ProjectSettings.globalize_path(dir),
		)
		_expect(command.error.is_empty(), "launch command built: %s" % command.path)
		if not _runner.is_empty() and command.error.is_empty():
			var output: Array = []
			var code: int = OS.execute(
				command.path,
				PackedStringArray(["--headless", "--quit-after", "30"]),
				output,
				true,
			)
			print("installed editor boot output: %s" % str(output).strip_edges().left(300))
			_expect(code == 0, "installed editor boots headless (exit %d)" % code)
	_finish(installer, base)


func _finish(installer: LauncherInstaller, base: String) -> void:
	installer.queue_free()
	_expect(LauncherFs.remove_tree(base, "user://"), "temporary install removed")
	if _failures.is_empty():
		print("LIVE GITHUB CHECK PASSED: %d checks OK." % _passed)
		quit(0)
	else:
		printerr("LIVE GITHUB CHECK FAILED: %d failed." % _failures.size())
		quit(1)
