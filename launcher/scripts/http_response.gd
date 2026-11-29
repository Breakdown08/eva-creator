class_name HttpResponse
extends RefCounted
## Outcome of one HTTP request (HTTPRequest.Result + HTTP status).

var result: int = HTTPRequest.RESULT_SUCCESS
var code: int = 0
var headers: PackedStringArray = PackedStringArray()
var body: PackedByteArray = PackedByteArray()


static func make(p_result: int, p_code: int, p_body: PackedByteArray) -> HttpResponse:
	var response: HttpResponse = HttpResponse.new()
	response.result = p_result
	response.code = p_code
	response.body = p_body
	return response


func header_value(header_name: String) -> String:
	var prefix: String = header_name.to_lower() + ":"
	for line: String in headers:
		if line.to_lower().begins_with(prefix):
			return line.substr(prefix.length()).strip_edges()
	return ""
