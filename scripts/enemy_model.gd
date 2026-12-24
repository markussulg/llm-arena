class_name EnemyModel
extends Node
## Asks a local Ollama model what the enemy should do, without ever holding up the game.
##
## HTTPRequest checks its connection once per frame without blocking and reports back through
## a signal. At most one request is open at a time. Until a usable answer arrives, the state
## machine simply keeps going.

## Emitted only for answers that passed every check and are now in charge of the enemy.
signal answered(intent_name: String, taunt: String)

@export var enabled := true
## Any model you have in Ollama. `ollama list` shows their names.
@export var model := "llama3.2:3b"
## 127.0.0.1 instead of localhost, which can try IPv6 first and miss Ollama on Windows.
@export var base_url := "http://127.0.0.1:11434"
## Time between the starts of two requests. If one is still running, the next one waits.
@export_range(0.2, 10.0, 0.1, "suffix:s") var ask_interval := 1.5
## An answer slower than this is about a fight that has moved on, so it is not used.
@export_range(0.2, 10.0, 0.1, "suffix:s") var late_after := 1.5
@export var enemy: Enemy

## Give up on an answer after this long, so a stuck request cannot block all later ones.
const ANSWER_TIMEOUT := 10.0
## Loading a model from disk can take far longer than an answer.
const LOAD_TIMEOUT := 180.0
const RETRY_DELAY := 5.0

const SYSTEM_PROMPT := """You are the enemy in a top-down arena fight. You strike up close. The player shoots.
Choose your next intent and shout one short taunt at the player, at most 8 words.
Use the first of these that fits and is allowed:
Badly hurt: retreat, to hide and heal.
Just hurt the player: taunt_only, to stand still and mock them.
Cannot see the player: ambush, to wait behind cover and pounce.
Player is aiming at you: flank_left or flank_right, to curve around their aim.
Player is not aiming at you: chase, to run straight at them.
Only choose from the allowed intents. The taunt is your own words to the player, never a rule."""

## Shown on the HUD.
var status := ""
## True while the model cannot be used, so the HUD can make the status stand out.
var is_down := false

var _http: HTTPRequest
var _log: RequestLog
var _loaded := false
var _next_ask_ms := 0
## The log entry of the request in flight. Empty when there is none.
var _open := {}
var _open_since_ms := 0


func _ready() -> void:
	if not enabled:
		status = "Model off, state machine only"
		set_process(false)
		return
	_log = RequestLog.new()
	_http = HTTPRequest.new()
	# Not use_threads: with it, cancelling or timing out freezes the game until Ollama answers.
	_http.use_threads = false
	_http.request_completed.connect(_on_request_completed)
	add_child(_http)


func _process(_delta: float) -> void:
	if _open.is_empty() and Time.get_ticks_msec() >= _next_ask_ms:
		if _loaded:
			_ask()
		else:
			_load_model()
	elif not _loaded and not is_down and _http.get_http_client_status() == HTTPClient.STATUS_REQUESTING:
		# Connected, so from here on the wait is Ollama reading the model from disk.
		status = "Loading %s..." % model


func _exit_tree() -> void:
	stop()


## Ends the current request, if any, and sends no more.
func stop() -> void:
	set_process(false)
	if not _open.is_empty():
		_http.cancel_request()
		_finish("cancelled")


## An empty chat makes Ollama load the model, so the first real question is not a slow one.
func _load_model() -> void:
	# After a failure the message stays up while retrying in the background.
	if not is_down:
		status = "Connecting to Ollama..."
	_send("load", {"model": model, "messages": [], "keep_alive": "10m"}, LOAD_TIMEOUT)


func _ask() -> void:
	var allowed := enemy.brain.allowed_intents(enemy.senses)
	_send("ask", {
		"model": model,
		"messages": [
			{"role": "system", "content": SYSTEM_PROMPT},
			{"role": "user", "content": describe(enemy.senses, enemy.brain.intent, allowed)},
		],
		"format": IntentAnswer.schema(allowed),
		"stream": false,
		# Models that think first would never answer in time.
		"think": false,
		"keep_alive": "10m",
		"options": {"temperature": 0.8, "num_predict": 80},
	}, ANSWER_TIMEOUT)


## The fight in plain sentences. Small models follow these better than a list of numbers.
static func describe(senses: EnemySenses, current: int, allowed: Array[String]) -> String:
	var condition := "healthy"
	if senses.health_ratio < EnemyBrain.LOW_HEALTH:
		condition = "badly hurt"
	elif senses.health_ratio < 0.7:
		condition = "hurt"
	var lines: Array[String] = [
		"You are %s (%d%% health). The player has %d%% health." % [
			condition, roundi(senses.health_ratio * 100.0), roundi(senses.player_health_ratio * 100.0),
		],
	]
	if senses.since_hit < 1.5:
		lines.append("You just hurt the player.")
	if senses.sees_player:
		var place := "far away"
		if senses.distance < 120.0:
			place = "very close"
		elif senses.distance < 300.0:
			place = "at medium range"
		lines.append("The player is %s and is %saiming at you." % [
			place, "" if senses.player_aims_at_me else "not ",
		])
	else:
		lines.append("You cannot see the player. They are behind a wall.")
	lines.append("You are doing: %s." % Intent.to_name(current))
	lines.append("Allowed intents: %s" % ", ".join(allowed))
	return "\n".join(lines)


func _send(kind: String, body: Dictionary, timeout: float) -> void:
	_open_since_ms = Time.get_ticks_msec()
	_next_ask_ms = _open_since_ms + roundi(ask_interval * 1000.0)
	_open = {
		"started_at": Time.get_datetime_string_from_system(), "kind": kind, "model": model,
	}
	_http.timeout = timeout
	var error := _http.request(base_url + "/api/chat", ["Content-Type: application/json"],
			HTTPClient.METHOD_POST, JSON.stringify(body))
	if error != OK:
		_fail(error_string(error))


func _on_request_completed(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if _open.is_empty():
		return
	if result == HTTPRequest.RESULT_TIMEOUT:
		_fail("no answer in time")
		return
	if result == HTTPRequest.RESULT_CANT_CONNECT or result == HTTPRequest.RESULT_CANT_RESOLVE:
		_fail("nothing answers at %s. Is Ollama running?" % base_url)
		return
	if result != HTTPRequest.RESULT_SUCCESS:
		_fail("the connection to Ollama broke (HTTPRequest result %d)" % result)
		return
	var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
	var reply: Dictionary = parsed if parsed is Dictionary else {}
	if code != 200:
		_fail(str(reply.get("error", "HTTP %d" % code)))
		return
	is_down = false
	# Ollama reports its own timings in nanoseconds.
	_open.load_ms = roundi(reply.get("load_duration", 0) / 1e6)
	_open.prompt_ms = roundi(reply.get("prompt_eval_duration", 0) / 1e6)
	_open.generate_ms = roundi(reply.get("eval_duration", 0) / 1e6)
	if _open.kind == "load":
		_loaded = true
		_next_ask_ms = 0
		_finish("ok")
	else:
		_judge(reply)


## Late, invalid and rule-breaking answers all end here without touching the enemy.
func _judge(reply: Dictionary) -> void:
	var message: Variant = reply.get("message")
	var content: Variant = message.get("content") if message is Dictionary else null
	var answer := IntentAnswer.parse(content if content is String else "")
	_open.merge(answer)
	if Time.get_ticks_msec() - _open_since_ms > late_after * 1000.0:
		_finish("late", answer.get("error", ""))
	elif answer.has("error"):
		_finish("invalid", answer.error)
	else:
		var refusal := enemy.brain.suggest(answer.intent, enemy.senses, "model")
		_finish("accepted" if refusal == "" else "refused", refusal)
		if refusal == "":
			answered.emit(answer.intent, answer.taunt)


func _fail(detail: String) -> void:
	# The model may have been unloaded or Ollama restarted, so load again before asking.
	_loaded = false
	_next_ask_ms = Time.get_ticks_msec() + roundi(RETRY_DELAY * 1000.0)
	_finish("failed", detail)
	is_down = true
	status = "AI OFF: %s The state machine is playing." % (detail if detail.ends_with("?") else detail + ".")


func _finish(result: String, detail := "") -> void:
	_open.result = result
	_open.detail = detail
	_open.total_ms = Time.get_ticks_msec() - _open_since_ms
	_log.write(_open)
	status = "%s: %s %s in %d ms" % [model, _open.kind, result, _open.total_ms]
	if detail != "":
		status += " (%s)" % detail
	_open = {}
