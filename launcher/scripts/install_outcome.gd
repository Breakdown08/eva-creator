class_name InstallOutcome
extends RefCounted
## Result of LauncherInstaller.install(); `error` is a user-facing message on failure.

var ok: bool = false
var error: String = ""
var entry: InstalledVersion = null
var meta: ReleaseMeta = null


static func failed(message: String) -> InstallOutcome:
	var outcome: InstallOutcome = InstallOutcome.new()
	outcome.error = message
	return outcome
