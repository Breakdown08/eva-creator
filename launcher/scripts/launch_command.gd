class_name LaunchCommand
extends RefCounted
## Process to start for the installed editor; `error` is a user-facing message on failure.

var path: String = ""
var args: PackedStringArray = PackedStringArray()
var error: String = ""
