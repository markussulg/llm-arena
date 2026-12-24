class_name EnemyMemory
extends RefCounted
## What the enemy did and said lately. The model gets the last few lines so that it varies,
## and a taunt that still comes out nearly the same as an earlier one is not spoken.

const SHOWN_TO_MODEL := 4
const REMEMBERED := 8
## Share of words two taunts may have in common, from 0 to 1, before they count as the same.
const SAME_TAUNT := 0.6

var _actions: Array[Dictionary] = []


func add(intent_name: String, taunt: String) -> void:
	_actions.append({"intent": intent_name, "taunt": taunt})
	if _actions.size() > REMEMBERED:
		_actions.pop_front()


func is_repeat(taunt: String) -> bool:
	var words := _words(taunt)
	return _actions.any(func(action: Dictionary) -> bool:
		return _overlap(words, _words(action.taunt)) >= SAME_TAUNT)


## Lines for the prompt, or none when nothing happened yet.
func describe() -> Array[String]:
	var lines: Array[String] = []
	if _actions.is_empty():
		return lines
	lines.append("Your last actions, oldest first:")
	for action in _actions.slice(-SHOWN_TO_MODEL):
		lines.append("- %s: \"%s\"" % [action.intent, action.taunt])
	lines.append("Say something new. Do not reuse those sentences or how they begin.")
	return lines


## The different words of a text, without case and punctuation.
static func _words(text: String) -> Dictionary:
	var plain := ""
	for letter in text.to_lower():
		if letter == " " or letter == "-":
			plain += " "
		elif not letter in ".,!?;:'\"’…":
			plain += letter
	var words := {}
	for word in plain.split(" ", false):
		words[word] = true
	return words


static func _overlap(a: Dictionary, b: Dictionary) -> float:
	var shared := a.keys().filter(func(word: String) -> bool: return b.has(word)).size()
	return float(shared) / maxi(1, a.size() + b.size() - shared)
