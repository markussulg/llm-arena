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
const MAX_TAUNT_LENGTH := 60

const SYSTEM_PROMPT := """You control the enemy in a top-down arena fight. The enemy strikes up close. The player shoots.
Pick one intent and say one short taunt to the player, at most 8 words.
chase: run straight at the player.
flank_left, flank_right: curve around the player to dodge their aim.
retreat: hide and heal.
ambush: wait behind cover and pounce when the player comes close.
taunt_only: stand still and mock the player.
Only pick an intent from the allowed list in the message. Vary your choices and your taunts."""

## Shown on the HUD.
var status := ""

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
	status = "Loading %s..." % model
	_send("load", {"model": model, "messages": [], "keep_alive": "10m"}, LOAD_TIMEOUT)


func _ask() -> void:
	_send("ask", {
		"model": model,
		"messages": [
			{"role": "system", "content": SYSTEM_PROMPT},
			{"role": "user", "content": describe(enemy.senses, enemy.brain)},
		],
		"format": answer_schema(),
		"stream": false,
		# Models that think first would never answer in time.
		"think": false,
		"keep_alive": "10m",
		"options": {"temperature": 0.8, "num_predict": 80},
	}, ANSWER_TIMEOUT)


static func answer_schema() -> Dictionary:
	return {
		"type": "object",
		"properties": {
			"intent": {"type": "string", "enum": Intent.NAMES},
			"taunt": {"type": "string", "maxLength": MAX_TAUNT_LENGTH},
		},
		"required": ["intent", "taunt"],
	}


## The fight as the model sees it.
static func describe(senses: EnemySenses, brain: EnemyBrain) -> String:
	var allowed: Array[String] = []
	for intent in Intent.NAMES.size():
		if brain.why_refused(intent, senses) == "":
			allowed.append(Intent.to_name(intent))
	return "\n".join([
		"Your health: %d%%" % roundi(senses.health_ratio * 100.0),
		"Player health: %d%%" % roundi(senses.player_health_ratio * 100.0),
		"Distance to player: %d (you can strike below %d)" % [senses.distance, Enemy.STRIKE_RANGE],
		"You can see the player: %s" % _yes_no(senses.sees_player),
		"Player is aiming at you: %s" % _yes_no(senses.player_aims_at_me),
		"Current intent: %s" % Intent.to_name(brain.intent),
		"Allowed intents: %s" % ", ".join(allowed),
	])


## Reads the model's JSON. Returns {intent, taunt}, or {error} if it is not what we asked for.
static func parse_answer(content: String) -> Dictionary:
	var json := JSON.new()
	if json.parse(content) != OK:
		return {"error": "not JSON"}
	if not json.data is Dictionary:
		return {"error": "not an object"}
	var intent_name: Variant = json.data.get("intent")
	var taunt: Variant = json.data.get("taunt")
	if not intent_name is String or Intent.from_name(intent_name) == Intent.INVALID:
		return {"error": "unknown intent"}
	if not taunt is String:
		return {"error": "no taunt"}
	var one_line := " ".join(taunt.split("\n", false)).strip_edges()
	return {"intent": intent_name, "taunt": one_line.left(MAX_TAUNT_LENGTH)}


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
	if result != HTTPRequest.RESULT_SUCCESS:
		_fail("cannot reach Ollama at %s" % base_url)
		return
	var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
	var reply: Dictionary = parsed if parsed is Dictionary else {}
	if code != 200:
		_fail(str(reply.get("error", "HTTP %d" % code)))
		return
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
	var answer := parse_answer(content if content is String else "")
	_open.merge(answer)
	if Time.get_ticks_msec() - _open_since_ms > late_after * 1000.0:
		_finish("late", answer.get("error", ""))
	elif answer.has("error"):
		_finish("invalid", answer.error)
	else:
		var refusal := enemy.brain.suggest(answer.intent, enemy.senses)
		_finish("accepted" if refusal == "" else "refused", refusal)
		if refusal == "":
			answered.emit(answer.intent, answer.taunt)


func _fail(detail: String) -> void:
	# The model may have been unloaded or Ollama restarted, so load again before asking.
	_loaded = false
	_next_ask_ms = Time.get_ticks_msec() + roundi(RETRY_DELAY * 1000.0)
	_finish("failed", detail)


func _finish(result: String, detail := "") -> void:
	_open.result = result
	_open.detail = detail
	_open.total_ms = Time.get_ticks_msec() - _open_since_ms
	_log.write(_open)
	status = "%s: %s %s in %d ms" % [model, _open.kind, result, _open.total_ms]
	if detail != "":
		status += " (%s)" % detail
	_open = {}


static func _yes_no(value: bool) -> String:
	return "yes" if value else "no"
