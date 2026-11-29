class_name ReleaseList
extends RefCounted
## Result of fetching and parsing the release list; `error` is empty on success.

var releases: Array[ReleaseInfo] = []
var error: String = ""
