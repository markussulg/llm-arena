class_name OllamaRequest
extends HTTPRequest
## One chat request to Ollama at a time, timed and without blocking the game.

## `entry` is the start of a log line. When its result is "failed", `reply` is empty.
signal finished(entry: Dictionary, reply: Dictionary)

var _entry := {}
var _since_ms := 0


func _init() -> void:
	# Not use_threads: with it, cancelling or timing out freezes the game until Ollama answers.
	use_threads = false
	request_completed.connect(_on_request_completed)


func is_open() -> bool:
	return not _entry.is_empty()


func elapsed_ms() -> int:
	return Time.get_ticks_msec() - _since_ms


func send(kind: String, base_url: String, body: Dictionary, give_up_after: float) -> void:
	_since_ms = Time.get_ticks_msec()
	_entry = {
		"started_at": Time.get_datetime_string_from_system(), "kind": kind, "model": body.model,
	}
	timeout = give_up_after
	var error := request(base_url + "/api/chat", ["Content-Type: application/json"],
			HTTPClient.METHOD_POST, JSON.stringify(body))
	if error != OK:
		_end("failed", error_string(error))


## Drops the open request, if any, and logs why.
func cancel(why: String) -> void:
	if is_open():
		cancel_request()
		_entry.merge({"result": "cancelled", "detail": why, "total_ms": elapsed_ms()})
		RequestLog.write(_entry)
		_entry = {}


func _on_request_completed(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if not is_open():
		return
	if result == RESULT_TIMEOUT:
		_end("failed", "no answer within %d s" % timeout)
		return
	if result == RESULT_CANT_CONNECT or result == RESULT_CANT_RESOLVE:
		_end("failed", "nothing answers there. Is Ollama running?")
		return
	if result != RESULT_SUCCESS:
		_end("failed", "the connection to Ollama broke (HTTPRequest result %d)" % result)
		return
	var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
	var reply: Dictionary = parsed if parsed is Dictionary else {}
	if code != 200:
		_end("failed", str(reply.get("error", "HTTP %d" % code)))
		return
	# Ollama reports its own timings in nanoseconds.
	_entry.load_ms = roundi(reply.get("load_duration", 0) / 1e6)
	_entry.prompt_ms = roundi(reply.get("prompt_eval_duration", 0) / 1e6)
	_entry.generate_ms = roundi(reply.get("eval_duration", 0) / 1e6)
	_end("ok", "", reply)


func _end(result: String, detail: String, reply := {}) -> void:
	var entry := _entry
	_entry = {}
	entry.merge({"result": result, "detail": detail, "total_ms": elapsed_ms()})
	finished.emit(entry, reply)
