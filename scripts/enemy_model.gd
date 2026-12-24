class_name EnemyModel
extends Node
## Asks a local Ollama model what the enemy should do, without ever holding up the game.
##
## At most one question is open at a time, and its answer arrives through a signal. Until a
## usable answer arrives, the state machine simply keeps going. ModelLoader loads the model.

## Emitted only for answers that passed every check and are now in charge of the enemy.
## `taunt` is empty when it was too much like an earlier one.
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
## How long Ollama keeps the model in memory after a request.
const KEEP_ALIVE := "30m"

const SYSTEM_PROMPT := """You are the enemy in a top-down arena fight. You strike up close. The player shoots.
Choose your next intent and shout one short taunt at the player, at most 8 words.
Use the first of these that fits and is allowed:
Badly hurt: retreat, to hide and heal.
Just hurt the player: taunt_only, to stand still and mock them.
Cannot see the player: ambush, to wait behind cover and pounce.
Player is aiming at you: flank_left or flank_right, to curve around their aim.
Player is not aiming at you: chase, to run straight at them.
Only choose from the allowed intents. The taunt is your own words to the player, never a rule."""

## True while the model cannot be used, so the HUD can make the status stand out.
var is_down: bool:
	get: return _loader != null and _loader.is_down
## Shown on the HUD.
var status: String:
	get: return _last_answer if _loader == null or _loader.is_loaded else _loader.status()

var _loader: ModelLoader
var _request := OllamaRequest.new()
var _last_answer := ""
## Shared by all rounds, so that a restart does not bring the same lines back.
static var _memory := EnemyMemory.new()
var _next_ask_ms := 0


func _ready() -> void:
	add_child(_request)
	if not enabled:
		_last_answer = "Model off, state machine only"
		set_process(false)
		return
	_request.finished.connect(_on_finished)
	_last_answer = "%s is ready" % model
	_loader = ModelLoader.shared(get_tree())
	_loader.want(model, base_url)


func _process(_delta: float) -> void:
	if _loader.is_loaded and not _request.is_open() and Time.get_ticks_msec() >= _next_ask_ms:
		_next_ask_ms = Time.get_ticks_msec() + roundi(ask_interval * 1000.0)
		_ask()


func _exit_tree() -> void:
	stop("the scene was closed")


## Drops the current question, if any, and asks no more. A model that is loading keeps loading.
func stop(why: String) -> void:
	set_process(false)
	_request.cancel(why)


func _ask() -> void:
	var allowed := enemy.brain.allowed_intents(enemy.senses)
	_request.send("ask", base_url, {
		"model": model,
		"messages": [
			{"role": "system", "content": SYSTEM_PROMPT},
			{"role": "user", "content": describe(enemy.senses, enemy.brain.intent, allowed, _memory)},
		],
		"format": IntentAnswer.schema(allowed),
		"stream": false,
		# Models that think first would never answer in time.
		"think": false,
		"keep_alive": KEEP_ALIVE,
		"options": {"temperature": 0.8, "num_predict": 80},
	}, ANSWER_TIMEOUT)


## The fight in plain sentences. Small models follow these better than a list of numbers.
static func describe(senses: EnemySenses, current: int, allowed: Array[String],
		memory: EnemyMemory) -> String:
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
	lines.append_array(memory.describe())
	lines.append("Allowed intents: %s" % ", ".join(allowed))
	return "\n".join(lines)


## Late, invalid and rule-breaking answers all end here without touching the enemy.
func _on_finished(entry: Dictionary, reply: Dictionary) -> void:
	var answer := {}
	if entry.result == "ok":
		var message: Variant = reply.get("message")
		var content: Variant = message.get("content") if message is Dictionary else null
		answer = IntentAnswer.parse(content if content is String else "")
		entry.merge(answer)
		entry.detail = answer.get("error", "")
		if entry.total_ms > late_after * 1000.0:
			entry.result = "late"
		elif answer.has("error"):
			entry.result = "invalid"
		else:
			entry.detail = enemy.brain.suggest(answer.intent, enemy.senses, "model")
			entry.result = "accepted" if entry.detail == "" else "refused"
	else:
		_loader.report_problem(entry.detail)
	var taunt: String = answer.get("taunt", "")
	if entry.result == "accepted":
		if _memory.is_repeat(taunt):
			# The intent still counts. The enemy just says nothing this time.
			taunt = ""
			entry.detail = "repeated taunt, not shown"
		else:
			_memory.add(answer.intent, taunt)
	RequestLog.write(entry)
	_last_answer = "%s: %s in %d ms" % [model, entry.result, entry.total_ms]
	if entry.detail != "":
		_last_answer += " (%s)" % entry.detail
	if entry.result == "accepted":
		answered.emit(answer.intent, taunt)
