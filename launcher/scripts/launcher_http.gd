class_name LauncherHttp
extends Node
## Sequential HTTP GET helper around HTTPRequest with a stall watchdog and progress reporting.
## Requests run without threads (polled on the main loop): cancelling a threaded HTTPRequest
## joins its thread and froze the window for as long as the socket stayed silent.

signal download_progress(downloaded: int, total: int)
signal _request_finished(response: HttpResponse)

const API_TIMEOUT_SEC: float = 30.0
const DOWNLOAD_CHUNK_BYTES: int = 1 << 20

## A file download without new bytes for this long is aborted (tests shorten it).
var stall_timeout_msec: int = 60000

var _active: HTTPRequest = null
var _last_bytes: int = 0
var _last_change_msec: int = 0


## GET `url`. When `to_file` is set the body is streamed to that file instead of memory.
func get_url(url: String, accept: String, to_file: String = "") -> HttpResponse:
	if _active != null:
		return HttpResponse.make(HTTPRequest.RESULT_REQUEST_FAILED, 0, PackedByteArray())
	var request: HTTPRequest = HTTPRequest.new()
	request.use_threads = false
	request.download_chunk_size = DOWNLOAD_CHUNK_BYTES
	request.max_redirects = 8
	request.accept_gzip = to_file.is_empty()
	request.timeout = API_TIMEOUT_SEC if to_file.is_empty() else 0.0
	request.download_file = to_file
	add_child(request)
	var _conn: int = request.request_completed.connect(_on_request_completed.bind(request))
	_active = request
	_last_bytes = 0
	_last_change_msec = Time.get_ticks_msec()
	var headers: PackedStringArray = PackedStringArray(
		["User-Agent: " + LauncherConfig.USER_AGENT, "Accept: " + accept],
	)
	var err: Error = request.request(url, headers)
	if err != OK:
		_release(request)
		return HttpResponse.make(HTTPRequest.RESULT_CANT_CONNECT, 0, PackedByteArray())
	var response: HttpResponse = await _request_finished
	return response


func cancel() -> void:
	if _active != null:
		var request: HTTPRequest = _active
		request.cancel_request()
		_release(request)
		_request_finished.emit(
			HttpResponse.make(HTTPRequest.RESULT_REQUEST_FAILED, 0, PackedByteArray())
		)


func _process(_delta: float) -> void:
	if _active == null:
		return
	var now: int = Time.get_ticks_msec()
	var downloaded: int = _active.get_downloaded_bytes()
	if downloaded != _last_bytes:
		_last_bytes = downloaded
		_last_change_msec = now
		download_progress.emit(downloaded, _active.get_body_size())
	elif not _active.download_file.is_empty() and now - _last_change_msec > stall_timeout_msec:
		var request: HTTPRequest = _active
		request.cancel_request()
		_release(request)
		_request_finished.emit(HttpResponse.make(HTTPRequest.RESULT_TIMEOUT, 0, PackedByteArray()))


func _exit_tree() -> void:
	cancel()


func _on_request_completed(
	result: int,
	response_code: int,
	headers: PackedStringArray,
	body: PackedByteArray,
	request: HTTPRequest,
) -> void:
	if request != _active:
		return
	_release(request)
	var response: HttpResponse = HttpResponse.make(result, response_code, body)
	response.headers = headers
	_request_finished.emit(response)


func _release(request: HTTPRequest) -> void:
	if _active == request:
		_active = null
	request.queue_free()
